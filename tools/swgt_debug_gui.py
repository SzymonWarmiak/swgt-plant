import json
import os
import queue
import shutil
import subprocess
import sys
import threading
import time
from datetime import datetime
import tkinter as tk
from tkinter import ttk, scrolledtext

pio_site = os.path.expanduser(r"~\.platformio\penv\Lib\site-packages")
if os.path.isdir(pio_site) and pio_site not in sys.path:
    sys.path.append(pio_site)

import serial
import serial.tools.list_ports

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(SCRIPT_DIR)
LOGS_DIR = os.path.join(SCRIPT_DIR, "logs")

BG = "#0f141b"
CARD = "#18202b"
INNER = "#111720"
BORDER = "#334155"
FG = "#f1f5f9"
MUTED = "#94a3b8"
GREEN = "#22c55e"
GREEN_BG = "#14532d"
YELLOW = "#facc15"
ORANGE = "#fb923c"
RED = "#f87171"
BLUE = "#38bdf8"
BLUE_BG = "#0c4a6e"
PURPLE = "#c084fc"
PURPLE_BG = "#4c1d95"

ENC_MAP = {
    0: "OPEN",
    1: "WEP",
    2: "WPA-PSK",
    3: "WPA2-PSK",
    4: "WPA/WPA2",
    5: "WPA2-ENT",
    6: "WPA3-PSK",
    7: "WPA2/WPA3",
}

FSM_NODES = {
    "Init": (182, 34),
    "CheckButton": (182, 92),
    "FactoryReset": (74, 156),
    "BlePairing": (74, 220),
    "ConnectWiFi": (290, 156),
    "ReadSensors": (182, 286),
    "SyncCloud": (182, 348),
    "DebugIdle": (74, 412),
    "Watering": (290, 412),
    "DeepSleep": (182, 476),
}

FSM_EDGES = [
    ("Init", "CheckButton"),
    ("CheckButton", "FactoryReset"),
    ("FactoryReset", "BlePairing"),
    ("CheckButton", "BlePairing"),
    ("CheckButton", "ConnectWiFi"),
    ("BlePairing", "ReadSensors"),
    ("ConnectWiFi", "ReadSensors"),
    ("ReadSensors", "SyncCloud"),
    ("SyncCloud", "Watering"),
    ("SyncCloud", "DebugIdle"),
    ("SyncCloud", "DeepSleep"),
    ("Watering", "DebugIdle"),
    ("Watering", "DeepSleep"),
    ("DebugIdle", "DeepSleep"),
]


def find_pio():
    found = shutil.which("pio")
    if found:
        return found
    candidates = [
        os.path.expanduser(r"~\.platformio\penv\Scripts\pio.exe"),
        os.path.expanduser(r"~\.platformio\penv\Scripts\platformio.exe"),
        os.path.expanduser("~/.platformio/penv/bin/pio"),
    ]
    for path in candidates:
        if os.path.isfile(path):
            return path
    return "pio"


def discover_firmware_targets():
    targets = []
    weather_main = os.path.join(ROOT_DIR, "src", "weather_station", "main_weather_station.cpp")
    if os.path.isfile(weather_main):
        targets.append({
            "label": "src/weather_station/main_weather_station.cpp  (SWGT Plant - ESP32-C3)",
            "path": "src/weather_station/main_weather_station.cpp",
            "supports_mode": True,
            "prod_env": "esp32-c3-devkitm-1",
            "debug_env": "esp32-c3-debug",
        })
    cam_main = os.path.join(ROOT_DIR, "src", "esp32_cam", "main_cam.cpp")
    if os.path.isfile(cam_main):
        targets.append({
            "label": "src/esp32_cam/main_cam.cpp  (SWGT Intercom - ESP32-CAM)",
            "path": "src/esp32_cam/main_cam.cpp",
            "supports_mode": True,
            "prod_env": "esp32-cam",
            "debug_env": "esp32-cam-debug",
        })
    pcb_test_dir = os.path.join(ROOT_DIR, "pcb_test")
    if os.path.isdir(pcb_test_dir):
        for fn in sorted(os.listdir(pcb_test_dir)):
            if fn.endswith(".cpp"):
                rel = f"pcb_test/{fn}"
                targets.append({
                    "label": f"{rel}  (Web PCB Tester - serwer WWW)",
                    "path": rel,
                    "supports_mode": False,
                    "prod_env": "pcb-test",
                    "debug_env": "pcb-test",
                })
    return targets


def rssi_quality(rssi):
    if rssi >= -55:
        return "Bardzo dobry"
    if rssi >= -67:
        return "Dobry"
    if rssi >= -78:
        return "Sredni"
    return "Slaby"


class SwgtDebugApp(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("SWGT Plant Rev 1.0 - Programator i Live FSM Debugger")
        self.geometry("1420x880")
        self.minsize(1180, 740)
        self.configure(bg=BG)

        self.pio_exe = find_pio()
        self.targets = discover_firmware_targets()
        self.rx_queue = queue.Queue()
        self.ser = None
        self.ser_lock = threading.Lock()
        self.stop_evt = threading.Event()
        self.connected = False
        self.want_connected = False
        self.flashing = False
        self.active_state = ""
        self.visited_states = set()
        self.saved_ssid = ""
        self.session_lines = []
        self.fsm_history = []
        self.last_wifi = {}
        self.last_wifi_scan = []
        self.last_ble = {}
        self.last_sensors = {}
        self.last_cloud_tx = {}
        self.last_cloud_rx = {}
        self.last_cloud_patch = {}
        self.last_cfg = {}
        self.last_pump = {}
        self.last_wake = {}
        self.device_id = ""
        self.boot_count = 0
        self.log_file_path = None
        self.log_file = None

        self.target_var = tk.StringVar(value=self.targets[0]["label"] if self.targets else "")
        self.mode_var = tk.StringVar(value="DEBUG")
        self.port_var = tk.StringVar(value="COM12")
        self.show_bt_var = tk.BooleanVar(value=False)
        self.auto_reconnect_var = tk.BooleanVar(value=True)
        self.no_sleep_var = tk.BooleanVar(value=True)
        self.hide_raw_dbg_var = tk.BooleanVar(value=True)
        self.auto_log_txt_var = tk.BooleanVar(value=True)
        self.cmd_var = tk.StringVar(value="")

        self._setup_styles()
        self._build_ui()
        self._init_session_log_file()
        self._refresh_ports(auto_select=True)
        self.after(60, self._process_queue)
        self.after(2000, self._periodic_port_scan)
        self.protocol("WM_DELETE_WINDOW", self._on_close)

    def _setup_styles(self):
        s = ttk.Style(self)
        s.theme_use("clam")
        s.configure("TFrame", background=BG)
        s.configure("Card.TFrame", background=CARD)
        s.configure("TLabel", background=BG, foreground=FG, font=("Segoe UI", 10))
        s.configure("Card.TLabel", background=CARD, foreground=FG, font=("Segoe UI", 10))
        s.configure("Title.TLabel", background=CARD, foreground=FG, font=("Segoe UI", 11, "bold"))
        s.configure("Muted.TLabel", background=CARD, foreground=MUTED, font=("Segoe UI", 9))
        s.configure("Val.TLabel", background=CARD, foreground=BLUE, font=("Consolas", 10, "bold"))
        s.configure("TButton", background="#253041", foreground=FG, borderwidth=1, focusthickness=0, padding=(10, 6), font=("Segoe UI", 9, "bold"))
        s.map("TButton", background=[("active", "#334155"), ("disabled", "#1e293b")], foreground=[("disabled", MUTED)])
        s.configure("Primary.TButton", background="#0284c7", foreground="#ffffff", padding=(12, 6), font=("Segoe UI", 9, "bold"))
        s.map("Primary.TButton", background=[("active", "#0ea5e9"), ("disabled", "#1e293b")])
        s.configure("Success.TButton", background="#15803d", foreground="#ffffff", padding=(12, 6), font=("Segoe UI", 9, "bold"))
        s.map("Success.TButton", background=[("active", "#16a34a"), ("disabled", "#1e293b")])
        s.configure("Warn.TButton", background="#b45309", foreground="#ffffff", padding=(10, 6), font=("Segoe UI", 9, "bold"))
        s.map("Warn.TButton", background=[("active", "#d97706"), ("disabled", "#1e293b")])
        s.configure("Danger.TButton", background="#b91c1c", foreground="#ffffff", padding=(10, 6), font=("Segoe UI", 9, "bold"))
        s.map("Danger.TButton", background=[("active", "#dc2626"), ("disabled", "#1e293b")])
        s.configure("TCheckbutton", background=CARD, foreground=FG, font=("Segoe UI", 9))
        s.map("TCheckbutton", background=[("active", CARD)])
        s.configure("TRadiobutton", background=CARD, foreground=FG, font=("Segoe UI", 9, "bold"))
        s.map("TRadiobutton", background=[("active", CARD)])
        s.configure("TCombobox", fieldbackground=INNER, background="#253041", foreground=FG, arrowcolor=FG, font=("Segoe UI", 10))
        s.configure("TNotebook", background=BG, borderwidth=0)
        s.configure("TNotebook.Tab", background="#253041", foreground=MUTED, padding=(14, 7), font=("Segoe UI", 10, "bold"))
        s.map("TNotebook.Tab", background=[("selected", CARD)], foreground=[("selected", FG)])
        s.configure("Treeview", background=INNER, foreground=FG, fieldbackground=INNER, rowheight=26, font=("Consolas", 10))
        s.configure("Treeview.Heading", background="#253041", foreground=FG, font=("Segoe UI", 10, "bold"))
        s.map("Treeview", background=[("selected", "#0284c7")])
        s.configure("TProgressbar", troughcolor="#253041", background=GREEN, thickness=14)
        s.configure("Flash.Horizontal.TProgressbar", troughcolor="#253041", background=BLUE, thickness=8)

    def _build_ui(self):
        top = tk.Frame(self, bg=CARD, highlightbackground=BORDER, highlightthickness=1, padx=14, pady=10)
        top.pack(fill="x", padx=12, pady=(10, 8))

        flash_row = ttk.Frame(top, style="Card.TFrame")
        flash_row.pack(fill="x")

        ttk.Label(flash_row, text="Firmware (src):", style="Title.TLabel").pack(side="left", padx=(0, 8))
        self.target_combo = ttk.Combobox(
            flash_row,
            textvariable=self.target_var,
            values=[t["label"] for t in self.targets],
            width=40,
            state="readonly",
        )
        self.target_combo.pack(side="left", padx=(0, 12))
        self.target_combo.bind("<<ComboboxSelected>>", lambda _e: self._on_target_change())

        ttk.Label(flash_row, text="Tryb:", style="Title.TLabel").pack(side="left", padx=(0, 6))
        self.rb_debug = ttk.Radiobutton(flash_row, text="DEBUG (USB nie spi)", variable=self.mode_var, value="DEBUG")
        self.rb_debug.pack(side="left", padx=(0, 8))
        self.rb_prod = ttk.Radiobutton(flash_row, text="PRODUKT (Deep Sleep)", variable=self.mode_var, value="PRODUKT")
        self.rb_prod.pack(side="left", padx=(0, 14))

        self.flash_btn = ttk.Button(flash_row, text="Wgraj (Build + Flash)", style="Success.TButton", command=lambda: self._start_pio(upload=True))
        self.flash_btn.pack(side="left", padx=4)
        self.clean_btn = ttk.Button(flash_row, text="Clean Start (Produkt)", style="Warn.TButton", command=self._start_clean_product)
        self.clean_btn.pack(side="left", padx=4)
        self.build_btn = ttk.Button(flash_row, text="Kompiluj", command=lambda: self._start_pio(upload=False))
        self.build_btn.pack(side="left", padx=4)

        self.flash_status_lbl = ttk.Label(flash_row, text="", style="Val.TLabel")
        self.flash_status_lbl.pack(side="right", padx=6)

        sep = tk.Frame(top, bg=BORDER, height=1)
        sep.pack(fill="x", pady=8)

        conn_row = ttk.Frame(top, style="Card.TFrame")
        conn_row.pack(fill="x")

        self.status_dot = tk.Canvas(conn_row, width=16, height=16, bg=CARD, highlightthickness=0)
        self.status_dot.pack(side="left", padx=(0, 6))
        self.dot_id = self.status_dot.create_oval(2, 2, 14, 14, fill=RED, outline="")

        ttk.Label(conn_row, text="Port COM:", style="Title.TLabel").pack(side="left", padx=(0, 6))
        self.port_combo = ttk.Combobox(conn_row, textvariable=self.port_var, width=28)
        self.port_combo.pack(side="left", padx=(0, 6))
        ttk.Button(conn_row, text="Odswiez", command=lambda: self._refresh_ports(auto_select=True)).pack(side="left", padx=2)
        ttk.Checkbutton(conn_row, text="Pokaz BT", variable=self.show_bt_var, command=lambda: self._refresh_ports(auto_select=False)).pack(side="left", padx=6)
        self.connect_btn = ttk.Button(conn_row, text="Polacz Serial", style="Primary.TButton", command=self._toggle_connect)
        self.connect_btn.pack(side="left", padx=6)
        ttk.Checkbutton(conn_row, text="Auto-Reconnect", variable=self.auto_reconnect_var).pack(side="left", padx=6)
        ttk.Checkbutton(conn_row, text="Nie usypiaj", variable=self.no_sleep_var, command=self._on_nosleep_toggle).pack(side="left", padx=6)

        self.conn_lbl = ttk.Label(conn_row, text="Rozlaczony", style="Muted.TLabel")
        self.conn_lbl.pack(side="right", padx=6)

        cmd_row = ttk.Frame(top, style="Card.TFrame")
        cmd_row.pack(fill="x", pady=(8, 0))
        ttk.Label(cmd_row, text="Akcje na zywo:", style="Muted.TLabel").pack(side="left", padx=(0, 10))
        ttk.Button(cmd_row, text="Skanuj Wi-Fi", style="Primary.TButton", command=lambda: self.send_cmd("CMD:SCAN_WIFI")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Pelny cykl FSM", command=lambda: self.send_cmd("CMD:CYCLE")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Czytaj czujniki", command=lambda: self.send_cmd("CMD:SENSORS")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Tryb BLE", style="Warn.TButton", command=lambda: self.send_cmd("CMD:BLE")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Stop BLE", command=lambda: self.send_cmd("CMD:STOP")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Test pompki", style="Warn.TButton", command=lambda: self.send_cmd("CMD:WATER")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Factory Reset", style="Danger.TButton", command=lambda: self.send_cmd("CMD:FACTORY_RESET")).pack(side="left", padx=3)
        ttk.Button(cmd_row, text="Uspij (DeepSleep)", command=lambda: self.send_cmd("CMD:SLEEP")).pack(side="left", padx=3)

        self.flash_bar = ttk.Progressbar(top, style="Flash.Horizontal.TProgressbar", mode="indeterminate")

        main = ttk.Frame(self)
        main.pack(fill="both", expand=True, padx=12, pady=(0, 12))
        main.columnconfigure(0, weight=0, minsize=400)
        main.columnconfigure(1, weight=1)
        main.rowconfigure(0, weight=1)

        left = tk.Frame(main, bg=CARD, highlightbackground=BORDER, highlightthickness=1, padx=12, pady=12)
        left.grid(row=0, column=0, sticky="nsew", padx=(0, 10))

        ttk.Label(left, text="Maszyna stanow na zywo (AppState FSM)", style="Title.TLabel").pack(anchor="w")
        self.fsm_detail_lbl = ttk.Label(left, text="Polacz lub kliknij 'Wgraj' w trybie DEBUG", style="Muted.TLabel")
        self.fsm_detail_lbl.pack(anchor="w", pady=(2, 8))

        self.fsm_canvas = tk.Canvas(left, width=366, height=512, bg=INNER, highlightbackground=BORDER, highlightthickness=1)
        self.fsm_canvas.pack(fill="x")
        self._draw_fsm()

        info = ttk.Frame(left, style="Card.TFrame", padding=(0, 10, 0, 0))
        info.pack(fill="x")
        self.info_vars = {}
        for key, label in [
            ("id", "Device ID"),
            ("boot", "Cykl / Pobudka"),
            ("wifi", "Wi-Fi"),
            ("ble", "BLE"),
            ("btn", "SW1 / SW2"),
        ]:
            r = ttk.Frame(info, style="Card.TFrame")
            r.pack(fill="x", pady=3)
            ttk.Label(r, text=label + ":", style="Muted.TLabel", width=15).pack(side="left")
            v = tk.StringVar(value="-")
            self.info_vars[key] = v
            ttk.Label(r, textvariable=v, style="Val.TLabel").pack(side="left", fill="x", expand=True)

        right = ttk.Frame(main)
        right.grid(row=0, column=1, sticky="nsew")
        right.rowconfigure(0, weight=3)
        right.rowconfigure(1, weight=2)
        right.columnconfigure(0, weight=1)

        self.nb = ttk.Notebook(right)
        self.nb.grid(row=0, column=0, sticky="nsew", pady=(0, 10))

        self._build_sensors_tab()
        self._build_wifi_tab()
        self._build_cloud_tab()
        self._build_history_tab()

        log_card = tk.Frame(right, bg=CARD, highlightbackground=BORDER, highlightthickness=1, padx=12, pady=10)
        log_card.grid(row=1, column=0, sticky="nsew")
        log_hdr = ttk.Frame(log_card, style="Card.TFrame")
        log_hdr.pack(fill="x", pady=(0, 6))
        ttk.Label(log_hdr, text="Konsola (Serial 115200 + Build / Flash)", style="Title.TLabel").pack(side="left")
        ttk.Checkbutton(log_hdr, text="Ukryj surowe @DBG", variable=self.hide_raw_dbg_var).pack(side="left", padx=12)
        ttk.Checkbutton(log_hdr, text="Auto-zapis .txt", variable=self.auto_log_txt_var, command=self._on_auto_log_toggle).pack(side="left", padx=6)
        ttk.Button(log_hdr, text="Zapisz raport .txt", style="Success.TButton", command=self._save_report_txt).pack(side="right", padx=3)
        ttk.Button(log_hdr, text="Folder logow", command=self._open_logs_folder).pack(side="right", padx=3)
        ttk.Button(log_hdr, text="Kopiuj", command=self._copy_logs).pack(side="right", padx=3)
        ttk.Button(log_hdr, text="Wyczysc", command=self._clear_logs).pack(side="right", padx=3)

        self.log_box = scrolledtext.ScrolledText(
            log_card,
            height=10,
            bg=INNER,
            fg=FG,
            insertbackground=FG,
            font=("Consolas", 10),
            borderwidth=1,
            relief="solid",
            state="disabled",
        )
        self.log_box.pack(fill="both", expand=True)
        for tag, color in [
            ("fsm", BLUE),
            ("wifi", "#60a5fa"),
            ("ble", PURPLE),
            ("sens", GREEN),
            ("cloud", YELLOW),
            ("pump", ORANGE),
            ("err", RED),
            ("tx", MUTED),
            ("pio", "#cbd5e1"),
        ]:
            self.log_box.tag_config(tag, foreground=color)

        cmd_bar = ttk.Frame(log_card, style="Card.TFrame")
        cmd_bar.pack(fill="x", pady=(6, 0))
        entry = tk.Entry(cmd_bar, textvariable=self.cmd_var, bg=INNER, fg=FG, insertbackground=FG, relief="solid", borderwidth=1, font=("Consolas", 10))
        entry.pack(side="left", fill="x", expand=True, padx=(0, 8))
        entry.bind("<Return>", lambda _e: self._send_manual_cmd())
        ttk.Button(cmd_bar, text="Wyslij komende", command=self._send_manual_cmd).pack(side="right")

    def _build_sensors_tab(self):
        tab = ttk.Frame(self.nb, style="Card.TFrame", padding=14)
        self.nb.add(tab, text="Czujniki & Pompka")

        grid = ttk.Frame(tab, style="Card.TFrame")
        grid.pack(fill="both", expand=True)
        grid.columnconfigure(0, weight=1)
        grid.columnconfigure(1, weight=1)

        self.s_vars = {}
        self.s_lbls = {}
        pairs = [
            ("bmp", "BMP280 (P2 · I2C 8/9)"),
            ("temp", "Temperatura (BMP280)"),
            ("pres", "Cisnienie (BMP280)"),
            ("hum", "Wilgotnosc pow. (DHT11)"),
            ("water", "Poziom wody (J4 · GPIO7)"),
            ("pump", "Pompka / MOSFET Q1 (GPIO5)"),
        ]
        for idx, (k, lbl) in enumerate(pairs):
            box = tk.Frame(grid, bg=INNER, highlightbackground=BORDER, highlightthickness=1, padx=14, pady=12)
            box.grid(row=idx // 2, column=idx % 2, sticky="nsew", padx=6, pady=6)
            tk.Label(box, text=lbl, bg=INNER, fg=MUTED, font=("Segoe UI", 10)).pack(anchor="w")
            v = tk.StringVar(value="-")
            self.s_vars[k] = v
            val_lbl = tk.Label(box, textvariable=v, bg=INNER, fg=FG, font=("Consolas", 15, "bold"))
            val_lbl.pack(anchor="w", pady=(5, 0))
            self.s_lbls[k] = val_lbl

        soil_box = tk.Frame(grid, bg=INNER, highlightbackground=BORDER, highlightthickness=1, padx=14, pady=12)
        soil_box.grid(row=3, column=0, columnspan=2, sticky="nsew", padx=6, pady=6)
        self.s_vars["soil1"] = tk.StringVar(value="Gleba #1 (J2 · GPIO0): -")
        tk.Label(soil_box, textvariable=self.s_vars["soil1"], bg=INNER, fg=FG, font=("Consolas", 11, "bold")).pack(anchor="w")
        self.soil1_bar = ttk.Progressbar(soil_box, maximum=100)
        self.soil1_bar.pack(fill="x", pady=(5, 12))

        self.s_vars["soil2"] = tk.StringVar(value="Gleba #2 (J3 · GPIO1): -")
        tk.Label(soil_box, textvariable=self.s_vars["soil2"], bg=INNER, fg=FG, font=("Consolas", 11, "bold")).pack(anchor="w")
        self.soil2_bar = ttk.Progressbar(soil_box, maximum=100)
        self.soil2_bar.pack(fill="x", pady=(5, 2))

    def _build_wifi_tab(self):
        tab = ttk.Frame(self.nb, style="Card.TFrame", padding=12)
        self.nb.add(tab, text="Sieci Wi-Fi (ESP32)")

        hdr = ttk.Frame(tab, style="Card.TFrame")
        hdr.pack(fill="x", pady=(0, 8))
        self.wifi_scan_lbl = ttk.Label(hdr, text="Kliknij 'Skanuj Wi-Fi', aby zobaczyc sieci 2.4 GHz widziane przez ESP32", style="Muted.TLabel")
        self.wifi_scan_lbl.pack(side="left")
        ttk.Button(hdr, text="Skanuj teraz", style="Primary.TButton", command=lambda: self.send_cmd("CMD:SCAN_WIFI")).pack(side="right")

        cols = ("ssid", "rssi", "qual", "ch", "enc")
        self.wifi_tree = ttk.Treeview(tab, columns=cols, show="headings", height=11)
        for c, txt, w in [
            ("ssid", "SSID (Nazwa sieci)", 280),
            ("rssi", "RSSI (dBm)", 100),
            ("qual", "Sygnal", 130),
            ("ch", "Kanal", 75),
            ("enc", "Szyfrowanie", 130),
        ]:
            self.wifi_tree.heading(c, text=txt)
            self.wifi_tree.column(c, width=w, anchor="w" if c == "ssid" else "center")
        self.wifi_tree.pack(fill="both", expand=True)

    def _build_cloud_tab(self):
        tab = ttk.Frame(self.nb, style="Card.TFrame", padding=12)
        self.nb.add(tab, text="Dane do Aplikacji / Chmury")
        tab.columnconfigure(0, weight=1)
        tab.columnconfigure(1, weight=1)
        tab.rowconfigure(1, weight=1)

        self.cloud_tx_lbl = ttk.Label(tab, text="Wyslany pomiar (POST measurements): -", style="Title.TLabel")
        self.cloud_tx_lbl.grid(row=0, column=0, sticky="w", padx=(0, 8), pady=(0, 6))
        self.cloud_rx_lbl = ttk.Label(tab, text="Odebrane z aplikacji (GET devices): -", style="Title.TLabel")
        self.cloud_rx_lbl.grid(row=0, column=1, sticky="w", padx=(8, 0), pady=(0, 6))

        self.tx_text = scrolledtext.ScrolledText(tab, height=11, bg=INNER, fg=GREEN, font=("Consolas", 10), state="disabled")
        self.tx_text.grid(row=1, column=0, sticky="nsew", padx=(0, 8))

        self.rx_text = scrolledtext.ScrolledText(tab, height=11, bg=INNER, fg=BLUE, font=("Consolas", 10), state="disabled")
        self.rx_text.grid(row=1, column=1, sticky="nsew", padx=(8, 0))

    def _build_history_tab(self):
        tab = ttk.Frame(self.nb, style="Card.TFrame", padding=12)
        self.nb.add(tab, text="Historia FSM")
        cols = ("time", "state", "detail", "ms")
        self.hist_tree = ttk.Treeview(tab, columns=cols, show="headings", height=12)
        for c, txt, w in [
            ("time", "Godzina", 95),
            ("state", "Stan FSM", 140),
            ("detail", "Szczegoly", 360),
            ("ms", "Uptime (ms)", 105),
        ]:
            self.hist_tree.heading(c, text=txt)
            self.hist_tree.column(c, width=w, anchor="w" if c in ("state", "detail") else "center")
        self.hist_tree.pack(fill="both", expand=True)

    def _draw_fsm(self):
        c = self.fsm_canvas
        c.delete("all")
        for src, dst in FSM_EDGES:
            x1, y1 = FSM_NODES[src]
            x2, y2 = FSM_NODES[dst]
            c.create_line(x1, y1 + 17, x2, y2 - 17, fill="#475569", width=1.8, arrow=tk.LAST, arrowshape=(8, 10, 3))

        self.node_rects = {}
        self.node_texts = {}
        for name, (x, y) in FSM_NODES.items():
            w = 112 if name in ("FactoryReset", "BlePairing", "ConnectWiFi", "Watering", "DebugIdle") else 132
            h = 34
            rect = c.create_rectangle(x - w / 2, y - h / 2, x + w / 2, y + h / 2, fill="#1e293b", outline="#64748b", width=2)
            txt = c.create_text(x, y, text=name, fill=FG, font=("Segoe UI", 9, "bold"))
            self.node_rects[name] = rect
            self.node_texts[name] = txt

    def _highlight_fsm(self, active_name, detail=""):
        self.active_state = active_name
        self.visited_states.add(active_name)
        self.fsm_detail_lbl.config(text=f"Aktualny stan: {active_name}" + (f" ({detail})" if detail else ""))
        for name, rect in self.node_rects.items():
            if name == active_name:
                fill = PURPLE_BG if name == "DeepSleep" else GREEN_BG
                out = PURPLE if name == "DeepSleep" else GREEN
                self.fsm_canvas.itemconfig(rect, fill=fill, outline=out, width=3)
                self.fsm_canvas.itemconfig(self.node_texts[name], fill="#ffffff")
            elif name in self.visited_states:
                self.fsm_canvas.itemconfig(rect, fill=BLUE_BG, outline=BLUE, width=2)
                self.fsm_canvas.itemconfig(self.node_texts[name], fill=FG)
            else:
                self.fsm_canvas.itemconfig(rect, fill="#1e293b", outline="#475569", width=1.5)
                self.fsm_canvas.itemconfig(self.node_texts[name], fill=MUTED)

    def _selected_target(self):
        lbl = self.target_var.get()
        for t in self.targets:
            if t["label"] == lbl:
                return t
        return self.targets[0] if self.targets else None

    def _selected_env(self):
        t = self._selected_target()
        if not t:
            return "esp32-c3-debug"
        if not t["supports_mode"]:
            return t["prod_env"]
        return t["debug_env"] if self.mode_var.get() == "DEBUG" else t["prod_env"]

    def _on_target_change(self):
        t = self._selected_target()
        state = "normal" if (t and t["supports_mode"]) else "disabled"
        self.rb_debug.config(state=state)
        self.rb_prod.config(state=state)

    def _refresh_ports(self, auto_select=False):
        ports = list(serial.tools.list_ports.comports())
        show_bt = self.show_bt_var.get()
        items = []
        esp_label = None
        for p in ports:
            hwid = (p.hwid or "").upper()
            desc = p.description or ""
            is_bt = ("BTHENUM" in hwid) or ("BLUETOOTH" in desc.upper())
            if is_bt and not show_bt:
                continue
            if "303A:1001" in hwid:
                label = f"{p.device} [ESP32-C3 USB]"
                esp_label = label
            else:
                label = f"{p.device} - {desc}"
            items.append(label)

        self.port_combo["values"] = items
        cur = self.port_var.get().strip()
        if esp_label:
            if auto_select or not cur or cur.split(" ")[0] == esp_label.split(" ")[0] or cur not in items:
                self.port_var.set(esp_label)
        elif auto_select and items and not cur:
            self.port_var.set(items[0])

    def _periodic_port_scan(self):
        if not self.flashing:
            self._refresh_ports(auto_select=False)
        self.after(2000, self._periodic_port_scan)

    def _selected_port_name(self):
        val = self.port_var.get().strip()
        return val.split(" ")[0] if val else ""

    def _start_clean_product(self):
        t = self._selected_target()
        if t and not t["supports_mode"] and self.targets:
            t = self.targets[0]
            self.target_var.set(t["label"])
            self._on_target_change()
        prod_env = t["prod_env"] if t else "esp32-c3-devkitm-1"
        self.mode_var.set("PRODUKT")
        self.no_sleep_var.set(False)
        self._start_pio(upload=True, erase_first=True, forced_env=prod_env)

    def _start_pio(self, upload=True, erase_first=False, forced_env=None):
        if self.flashing:
            return
        env = forced_env or self._selected_env()
        port = self._selected_port_name()
        if upload and not port:
            self._append_log("Wybierz lub wpisz port COM (np. COM12) przed wgraniem!", "err")
            return

        was_connected = self.want_connected
        if self.want_connected or self.connected:
            self.want_connected = False
            self.stop_evt.set()
            self._close_serial()
            self._set_conn_ui(False, "Zwolniono port na czas wgrywania...")

        self.flashing = True
        self.flash_btn.config(state="disabled")
        self.clean_btn.config(state="disabled")
        self.build_btn.config(state="disabled")
        self.connect_btn.config(state="disabled")
        action_lbl = "Clean Start (Erase + Flash)" if erase_first else ("Wgrywanie" if upload else "Kompilacja")
        self.flash_status_lbl.config(text=f"{action_lbl} [{env}]...")
        self.flash_bar.pack(fill="x", pady=(8, 0))
        self.flash_bar.start(12)

        t = threading.Thread(target=self._pio_worker, args=(env, port, upload, erase_first, was_connected), daemon=True)
        t.start()

    def _run_pio_step(self, cmd):
        self.rx_queue.put(("log", f"=== Uruchamiam: {' '.join(cmd)} ===", "fsm"))
        try:
            proc = subprocess.Popen(
                cmd,
                cwd=ROOT_DIR,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                encoding="utf-8",
                errors="replace",
                creationflags=0x08000000 if os.name == "nt" else 0,
            )
            for raw_line in proc.stdout:
                line = raw_line.rstrip("\r\n")
                if not line:
                    continue
                tag = "pio"
                if "SUCCESS" in line or "Hash of data verified" in line or "Chip erase completed" in line:
                    tag = "sens"
                elif "FAILED" in line or "Error" in line or "fatal" in line.lower():
                    tag = "err"
                elif "Writing at" in line or "Uploading" in line or "Erasing" in line:
                    tag = "wifi"
                self.rx_queue.put(("log", line, tag))
            return proc.wait()
        except Exception as exc:
            self.rx_queue.put(("log", f"Blad uruchamiania PlatformIO: {exc}", "err"))
            return 1

    def _pio_worker(self, env, port, upload, erase_first, reconnect_after):
        rc = 0
        if erase_first and upload:
            self.rx_queue.put(("log", "=== CLEAN START [1/2]: Czyszczenie pamieci Flash / NVS (kasowanie Wi-Fi i ustawien) ===", "pump"))
            erase_cmd = [self.pio_exe, "run", "-e", env, "--target", "erase", "--upload-port", port]
            rc = self._run_pio_step(erase_cmd)
            if rc == 0:
                self.rx_queue.put(("log", "=== Flash wyczyszczony. Czekam 1.5s przed wgraniem czystego firmware... ===", "sens"))
                time.sleep(1.5)

        if rc == 0:
            if erase_first:
                self.rx_queue.put(("log", "=== CLEAN START [2/2]: Wgrywanie czystego firmware PRODUKT (Deep Sleep, brak Wi-Fi) ===", "fsm"))
            cmd = [self.pio_exe, "run", "-e", env]
            if upload:
                cmd += ["--target", "upload", "--upload-port", port]
            rc = self._run_pio_step(cmd)

        self.rx_queue.put(("pio_done", rc, (env, port, upload, erase_first, reconnect_after)))

    def _on_pio_done(self, rc, meta):
        env, port, upload, erase_first, reconnect_after = meta
        self.flashing = False
        self.flash_bar.stop()
        self.flash_bar.pack_forget()
        self.flash_btn.config(state="normal")
        self.clean_btn.config(state="normal")
        self.build_btn.config(state="normal")
        self.connect_btn.config(state="normal")

        if rc == 0:
            self.flash_status_lbl.config(text=f"OK (Clean): {env}" if erase_first else f"OK: {env}")
            if erase_first:
                self.saved_ssid = ""
                self._append_log(f"=== CLEAN START ZAKONCZONY ({env}) - zero zapisanego Wi-Fi, plytka startuje w trybie parowania BLE ===", "sens")
            else:
                self._append_log(f"=== ZAKONCZONO SUKCESEM ({env}) ===", "sens")
            if upload:
                if env.endswith("-debug"):
                    self.no_sleep_var.set(True)
                elif env in ("esp32-c3-devkitm-1", "esp32-cam"):
                    self.no_sleep_var.set(False)
                self.visited_states.clear()
                self.after(600, lambda: self._connect_port(port))
            elif reconnect_after and port:
                self.after(400, lambda: self._connect_port(port))
        else:
            self.flash_status_lbl.config(text=f"BLAD ({rc})")
            self._append_log(f"=== BLAD KOMPILACJI/WGRYWANIA (kod {rc}). Jesli ESP32 spalo: przytrzymaj BOOT, kliknij RST, pusc BOOT i kliknij ponownie. ===", "err")

    def _connect_port(self, port):
        if self.flashing or not port:
            return
        if self.want_connected:
            return
        self.want_connected = True
        self.stop_evt.clear()
        self.connect_btn.config(text="Rozlacz")
        t = threading.Thread(target=self._serial_worker, args=(port,), daemon=True)
        t.start()

    def _toggle_connect(self):
        if self.flashing:
            return
        if self.want_connected:
            self.want_connected = False
            self.stop_evt.set()
            self._close_serial()
            self._set_conn_ui(False, "Rozlaczony")
            self.connect_btn.config(text="Polacz Serial")
        else:
            port = self._selected_port_name()
            if not port:
                self._append_log("Wybierz lub wpisz port COM (np. COM12).", "err")
                return
            self._connect_port(port)

    def _close_serial(self):
        with self.ser_lock:
            if self.ser is not None:
                try:
                    self.ser.close()
                except Exception:
                    pass
                self.ser = None
        self.connected = False

    def _serial_worker(self, port):
        while self.want_connected and not self.stop_evt.is_set():
            try:
                s = serial.Serial()
                s.port = port
                s.baudrate = 115200
                s.timeout = 0.2
                s.dtr = False
                s.rts = False
                s.open()
                with self.ser_lock:
                    self.ser = s
                self.connected = True
                self.rx_queue.put(("conn", True, f"Polaczono z {port} (115200)"))
                time.sleep(0.15)
                if self.no_sleep_var.get():
                    self._write_raw("CMD:NOSLEEP=1\n")
                self._write_raw("CMD:PING\n")

                buf = bytearray()
                while self.want_connected and not self.stop_evt.is_set():
                    chunk = s.read(256)
                    if chunk:
                        buf.extend(chunk)
                        while b"\n" in buf:
                            idx = buf.index(b"\n")
                            line = bytes(buf[:idx]).decode("utf-8", errors="replace").rstrip("\r")
                            del buf[: idx + 1]
                            self.rx_queue.put(("line", line, ""))
                    else:
                        time.sleep(0.02)
            except Exception:
                self._close_serial()
                if not self.want_connected:
                    break
                if self.auto_reconnect_var.get():
                    self.rx_queue.put(("conn", False, f"Czekam na {port} (wybudz przyciskiem lub wgraj DEBUG)..."))
                    time.sleep(0.7)
                else:
                    self.rx_queue.put(("conn", False, f"Brak portu {port}"))
                    self.want_connected = False
                    break

    def _write_raw(self, text):
        with self.ser_lock:
            if self.ser is not None and self.ser.is_open:
                try:
                    self.ser.write(text.encode("utf-8"))
                    self.ser.flush()
                    return True
                except Exception:
                    return False
        return False

    def send_cmd(self, cmd):
        if not self.connected:
            self._append_log(f"Brak polaczenia Serial - nie wyslano: {cmd}", "err")
            return
        if self._write_raw(cmd + "\n"):
            self._append_log(f">> {cmd}", "tx")

    def _send_manual_cmd(self):
        cmd = self.cmd_var.get().strip()
        if cmd:
            self.send_cmd(cmd)
            self.cmd_var.set("")

    def _on_nosleep_toggle(self):
        if self.connected:
            self.send_cmd("CMD:NOSLEEP=1" if self.no_sleep_var.get() else "CMD:NOSLEEP=0")

    def _set_conn_ui(self, ok, text):
        self.status_dot.itemconfig(self.dot_id, fill=GREEN if ok else RED)
        self.conn_lbl.config(text=text)
        if not self.want_connected:
            self.connect_btn.config(text="Polacz Serial")

    def _set_textbox(self, widget, content):
        widget.config(state="normal")
        widget.delete("1.0", "end")
        widget.insert("1.0", content)
        widget.config(state="disabled")

    def _init_session_log_file(self):
        os.makedirs(LOGS_DIR, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        self.log_file_path = os.path.join(LOGS_DIR, f"session_{stamp}.txt")
        if self.auto_log_txt_var.get():
            try:
                self.log_file = open(self.log_file_path, "a", encoding="utf-8")
                self.log_file.write(f"=== SWGT Plant Debug Session ({datetime.now().strftime('%Y-%m-%d %H:%M:%S')}) ===\n")
                self.log_file.flush()
            except Exception:
                self.log_file = None

    def _on_auto_log_toggle(self):
        if self.auto_log_txt_var.get():
            if self.log_file is None:
                self._init_session_log_file()
            self._append_log(f"Auto-zapis logow wlaczony: {self.log_file_path}", "fsm")
        else:
            if self.log_file is not None:
                try:
                    self.log_file.close()
                except Exception:
                    pass
                self.log_file = None
            self._append_log("Auto-zapis logow wylaczony.", "tx")

    def _open_logs_folder(self):
        os.makedirs(LOGS_DIR, exist_ok=True)
        if os.name == "nt":
            os.startfile(LOGS_DIR)

    def _save_report_txt(self):
        os.makedirs(LOGS_DIR, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        dev = self.device_id or "UNKNOWN"
        path = os.path.join(LOGS_DIR, f"raport_{dev}_{stamp}.txt")

        lines = []
        lines.append("==================================================================")
        lines.append("SWGT PLANT REV 1.0 - RAPORT DIAGNOSTYCZNY I WERYFIKACJA ZALOZEN")
        lines.append("==================================================================")
        lines.append(f"Data wygenerowania : {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
        lines.append(f"Port COM           : {self._selected_port_name() or '-'}")
        lines.append(f"Wybrany cel / tryb : {self._selected_env()} ({self.mode_var.get()})")
        lines.append(f"Device ID          : {self.device_id or '-'}")
        lines.append(f"Cykl / Pobudka     : #{self.boot_count} | {self.last_wake.get('label', '-')}")
        lines.append("")
        lines.append("--- 1. WERYFIKACJA ZALOZEN (PASS / WARN / FAIL) ---")

        id_ok = self.device_id.startswith("SWGT-") and len(self.device_id) >= 8
        lines.append(f"[{'PASS' if id_ok else 'FAIL'}] Unikalne ID plytki SWGT-XXXX : {self.device_id or 'brak'}")

        w_st = self.last_wifi.get("status", "")
        if w_st == "connected":
            lines.append(f"[PASS] Polaczenie Wi-Fi             : {self.last_wifi.get('ssid','')} ({self.last_wifi.get('ip','')}, {self.last_wifi.get('rssi',0)} dBm)")
        elif w_st:
            lines.append(f"[FAIL] Polaczenie Wi-Fi             : status={w_st}, ssid={self.last_wifi.get('ssid','')}")
        else:
            lines.append("[INFO] Polaczenie Wi-Fi             : brak danych w tej sesji")

        if self.last_wifi_scan:
            lines.append(f"[PASS] Skan sieci Wi-Fi 2.4 GHz     : wykryto {len(self.last_wifi_scan)} sieci")
        else:
            lines.append("[INFO] Skan sieci Wi-Fi 2.4 GHz     : nie wykonano skanu")

        if self.last_sensors:
            bmp_ok = bool(self.last_sensors.get("bmpOk"))
            dht_ok = bool(self.last_sensors.get("dhtFresh"))
            w_ok = bool(self.last_sensors.get("waterOk"))
            s1 = self.last_sensors.get("soil1", 0)
            s1r = self.last_sensors.get("soil1Raw", 0)
            s2 = self.last_sensors.get("soil2", 0)
            s2r = self.last_sensors.get("soil2Raw", 0)
            lines.append(f"[{'PASS' if bmp_ok else 'FAIL'}] BMP280 (temp / cisnienie)      : {self.last_sensors.get('temp',0):.2f} C, {self.last_sensors.get('pres',0):.2f} hPa")
            lines.append(f"[{'PASS' if dht_ok else 'WARN'}] DHT11 (wilgotnosc powietrza)   : {self.last_sensors.get('hum',0):.1f}% ({'swiezy odczyt' if dht_ok else 'fallback RTC'})")
            lines.append(f"[PASS] Czujnik gleby #1 (J2 GPIO0)  : {s1:.1f}% (ADC raw={s1r})")
            lines.append(f"[PASS] Czujnik gleby #2 (J3 GPIO1)  : {s2:.1f}% (ADC raw={s2r})")
            lines.append(f"[{'PASS' if w_ok else 'WARN'}] Poziom wody (J4 GPIO7)         : {'WODA OK (HIGH)' if w_ok else 'BRAK WODY / ZWARTY (LOW)'}")
        else:
            lines.append("[INFO] Czujniki                     : brak odczytu w tej sesji")

        tx_http = self.last_cloud_tx.get("http", 0)
        if tx_http:
            ok_tx = 200 <= tx_http < 300
            lines.append(f"[{'PASS' if ok_tx else 'FAIL'}] Wysylka pomiaru (POST)         : HTTP {tx_http}")
        else:
            lines.append("[INFO] Wysylka pomiaru (POST)       : brak wysylki w tej sesji")

        rx_http = self.last_cloud_rx.get("http", 0)
        if rx_http:
            ok_rx = 200 <= rx_http < 300
            lines.append(f"[{'PASS' if ok_rx else 'FAIL'}] Odczyt ustawien apki (GET)     : HTTP {rx_http}")
        else:
            lines.append("[INFO] Odczyt ustawien apki (GET)   : brak odczytu w tej sesji")

        if self.last_pump:
            lines.append(f"[INFO] Pompka / podlewanie          : active={self.last_pump.get('active')}, sec={self.last_pump.get('sec')}, reason={self.last_pump.get('reason')}, waterOk={self.last_pump.get('waterOk')}")
        if self.last_ble:
            lines.append(f"[INFO] Parowanie BLE                : status={self.last_ble.get('status')}, info={self.last_ble.get('info')}, proba={self.last_ble.get('attempt')}")

        lines.append("")
        lines.append("--- 2. SIECI WI-FI 2.4 GHZ WIDZIANE PRZEZ ESP32 ---")
        if self.last_wifi_scan:
            lines.append(f"{'SSID':<30} | {'RSSI':>8} | {'Sygnal':<13} | {'Ch':>2} | Szyfrowanie")
            lines.append("-" * 74)
            for n in self.last_wifi_scan:
                ssid = (n.get("ssid") or "<ukryta>")[:30]
                rssi = n.get("rssi", -100)
                enc = ENC_MAP.get(n.get("enc", 0), str(n.get("enc", "")))
                lines.append(f"{ssid:<30} | {rssi:>4} dBm | {rssi_quality(rssi):<13} | {n.get('ch',0):>2} | {enc}")
        else:
            lines.append("(brak wynikow skanowania)")

        lines.append("")
        lines.append("--- 3. DANE WYSLANE DO CHMURY / APLIKACJI (POST /measurements) ---")
        lines.append(self.last_cloud_tx.get("tx", "(brak)") or "(brak)")

        lines.append("")
        lines.append("--- 4. USTAWIENIA ODEBRANE Z APLIKACJI (GET /devices) ---")
        lines.append(self.last_cloud_rx.get("rx", "(brak)") or "(brak)")
        if self.last_cloud_patch:
            lines.append(f"Ostatni PATCH (HTTP {self.last_cloud_patch.get('http')}): {self.last_cloud_patch.get('tx')}")

        lines.append("")
        lines.append("--- 5. HISTORIA PRZEJSC MASZYNY STANOW (FSM) ---")
        if self.fsm_history:
            for ts, st, det, ms in self.fsm_history:
                lines.append(f"[{ts}] {st:<14} (+{ms:>7} ms) | {det}")
        else:
            lines.append("(brak przejsc FSM)")

        lines.append("")
        lines.append("--- 6. PELNY LOG KONSOLI SERIAL ---")
        lines.extend(self.session_lines if self.session_lines else ["(brak logow)"])

        try:
            with open(path, "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
            self.flash_status_lbl.config(text=f"Raport: {os.path.basename(path)}")
            self._append_log(f"Zapisano raport diagnostyczny: {path}", "sens")
        except Exception as exc:
            self._append_log(f"Blad zapisu raportu .txt: {exc}", "err")

    def _append_log(self, text, tag=None):
        ts = datetime.now().strftime("%H:%M:%S")
        line = f"[{ts}] {text}"
        self.session_lines.append(line)
        if len(self.session_lines) > 5000:
            self.session_lines = self.session_lines[-4000:]
        if self.auto_log_txt_var.get() and self.log_file is not None:
            try:
                self.log_file.write(line + "\n")
                self.log_file.flush()
            except Exception:
                pass
        self.log_box.config(state="normal")
        if tag:
            self.log_box.insert("end", line + "\n", tag)
        else:
            self.log_box.insert("end", line + "\n")
        self.log_box.see("end")
        self.log_box.config(state="disabled")

    def _clear_logs(self):
        self.log_box.config(state="normal")
        self.log_box.delete("1.0", "end")
        self.log_box.config(state="disabled")

    def _copy_logs(self):
        txt = self.log_box.get("1.0", "end")
        self.clipboard_clear()
        self.clipboard_append(txt)

    def _handle_dbg(self, data):
        t = data.get("t")
        now_s = datetime.now().strftime("%H:%M:%S")

        if t == "pong":
            self.device_id = data.get("id", self.device_id)
            self.boot_count = data.get("boot", self.boot_count)
            self.info_vars["id"].set(data.get("id", "-"))
            self._append_log(f"PONG: {data.get('id')} | cykl #{data.get('boot')} | noSleep={data.get('noSleep')}", "fsm")

        elif t == "wake":
            self.visited_states.clear()
            self.last_wake = data
            self.device_id = data.get("id", self.device_id)
            self.boot_count = data.get("boot", self.boot_count)
            self.info_vars["id"].set(data.get("id", "-"))
            self.info_vars["boot"].set(f"#{data.get('boot', '?')} · {data.get('label', '')}")
            if self.no_sleep_var.get():
                self._write_raw("CMD:NOSLEEP=1\n")

        elif t == "fsm":
            st = data.get("state", "")
            det = data.get("detail", "")
            ms = data.get("ms", 0)
            self.device_id = data.get("id", self.device_id)
            self.boot_count = data.get("boot", self.boot_count)
            self.info_vars["id"].set(data.get("id", "-"))
            self._highlight_fsm(st, det)
            self.fsm_history.append((now_s, st, det, ms))
            self.hist_tree.insert("", 0, values=(now_s, st, det, ms))
            self._append_log(f"[FSM] -> {st} ({det})", "fsm")
            if st == "Init" and self.no_sleep_var.get():
                self._write_raw("CMD:NOSLEEP=1\n")

        elif t == "wifi":
            self.last_wifi = data
            status = data.get("status", "")
            ssid = data.get("ssid", "")
            ip = data.get("ip", "")
            rssi = data.get("rssi", 0)
            att = data.get("attempt", 0)
            if ssid:
                self.saved_ssid = ssid
            if status == "connected":
                self.info_vars["wifi"].set(f"OK · {ssid} ({ip}, {rssi} dBm)")
            elif status == "connecting":
                self.info_vars["wifi"].set(f"Laczenie #{att} z {ssid}...")
            elif status == "disconnected":
                self.info_vars["wifi"].set("Wylaczone (OFF)")
            else:
                self.info_vars["wifi"].set(f"BLAD ({status}) · {ssid}")
            self._append_log(f"[Wi-Fi] {status} | {ssid} {ip} {rssi} dBm", "wifi" if status == "connected" else "err")

        elif t == "wifi_scan":
            nets = data.get("nets", [])
            self.last_wifi_scan = nets
            self.wifi_scan_lbl.config(text=f"Wykryto sieci 2.4 GHz: {data.get('count', len(nets))} (skan {now_s})")
            for row in self.wifi_tree.get_children():
                self.wifi_tree.delete(row)
            for n in nets:
                ssid = n.get("ssid", "<ukryta>") or "<ukryta>"
                if ssid == self.saved_ssid:
                    ssid = f"* {ssid}"
                rssi = n.get("rssi", -100)
                enc = ENC_MAP.get(n.get("enc", 0), str(n.get("enc", "")))
                self.wifi_tree.insert("", "end", values=(ssid, f"{rssi} dBm", rssi_quality(rssi), n.get("ch", "-"), enc))
            self._append_log(f"[Wi-Fi SCAN] ESP32 widzi {len(nets)} sieci 2.4 GHz", "wifi")
            self.nb.select(1)

        elif t == "ble":
            self.last_ble = data
            st = data.get("status", "")
            info = data.get("info", "")
            att = data.get("attempt", 0)
            self.info_vars["ble"].set(f"{st} ({info}, proba {att})")
            self._append_log(f"[BLE] {st} · {info} (proba {att})", "ble")

        elif t == "sensors":
            self.last_sensors = data
            bmp_ok = data.get("bmpOk", False)
            dht_fresh = data.get("dhtFresh", False)
            self.s_vars["bmp"].set("OK (aktywny)" if bmp_ok else "BLAD / BRAK")
            self.s_lbls["bmp"].config(fg=GREEN if bmp_ok else RED)
            self.s_vars["temp"].set(f"{data.get('temp', 0):.2f} °C" if bmp_ok else "NaN")
            self.s_vars["pres"].set(f"{data.get('pres', 0):.2f} hPa" if bmp_ok else "NaN")
            self.s_vars["hum"].set(f"{data.get('hum', 0):.1f} % ({'DHT11 OK' if dht_fresh else 'RTC fallback'})")
            self.s_lbls["hum"].config(fg=GREEN if dht_fresh else ORANGE)
            w_ok = data.get("waterOk", False)
            self.s_vars["water"].set("WODA OK (HIGH)" if w_ok else "BRAK WODY (LOW)")
            self.s_lbls["water"].config(fg=GREEN if w_ok else RED)

            s1 = float(data.get("soil1", 0))
            s1r = int(data.get("soil1Raw", 0))
            self.s_vars["soil1"].set(f"Gleba #1 (J2 · GPIO0): {s1:.1f}%   (ADC raw: {s1r})")
            self.soil1_bar["value"] = max(0, min(100, s1))

            s2 = float(data.get("soil2", 0))
            s2r = int(data.get("soil2Raw", 0))
            self.s_vars["soil2"].set(f"Gleba #2 (J3 · GPIO1): {s2:.1f}%   (ADC raw: {s2r})")
            self.soil2_bar["value"] = max(0, min(100, s2))

            self._append_log(
                f"[CZUJNIKI] T={data.get('temp',0):.2f}C P={data.get('pres',0):.1f}hPa H={data.get('hum',0):.1f}%({'OK' if dht_fresh else 'FB'}) S1={s1:.0f}%({s1r}) S2={s2:.0f}%({s2r}) W={'OK' if w_ok else 'BRAK'}",
                "sens",
            )

        elif t == "cloud":
            ep = data.get("ep", "")
            method = data.get("method", "")
            http_c = data.get("http", 0)
            tx = data.get("tx", "")
            rx = data.get("rx", "")
            ok_tag = "cloud" if 200 <= http_c < 300 else "err"
            self._append_log(f"[CHMURA] {method} /{ep} -> HTTP {http_c}", ok_tag)
            if ep == "measurements" and tx:
                self.last_cloud_tx = data
                self.cloud_tx_lbl.config(text=f"Wyslany pomiar ({method} /{ep} · HTTP {http_c} · {now_s})")
                try:
                    pretty = json.dumps(json.loads(tx), indent=2, ensure_ascii=False)
                except Exception:
                    pretty = tx
                self._set_textbox(self.tx_text, pretty)
            elif ep == "devices" and method == "GET" and rx:
                self.last_cloud_rx = data
                self.cloud_rx_lbl.config(text=f"Odebrane z aplikacji (GET /devices · HTTP {http_c} · {now_s})")
                try:
                    pretty = json.dumps(json.loads(rx), indent=2, ensure_ascii=False)
                except Exception:
                    pretty = rx
                self._set_textbox(self.rx_text, pretty)
            elif ep == "devices" and method == "PATCH" and tx:
                self.last_cloud_patch = data
                self._append_log(f"[CHMURA PATCH] {tx}", ok_tag)

        elif t == "cfg":
            self.last_cfg = data
            summary = (
                f"valid={data.get('valid')} | sleep={data.get('sleepMin', 30)}m | auto={data.get('auto')} | "
                f"prog={data.get('thr')}% | czas={data.get('dur')}s | water_now={data.get('pending')} | co={data.get('intH')}h"
            )
            self._append_log(f"[USTAWIENIA APKI] {summary}", "cloud")

        elif t == "pump":
            self.last_pump = data
            act = data.get("active", False)
            sec = data.get("sec", 0)
            reason = data.get("reason", "")
            if act:
                self.s_vars["pump"].set(f"PRACUJE ({sec}s · {reason})")
                self.s_lbls["pump"].config(fg=ORANGE)
            elif reason == "no_water":
                self.s_vars["pump"].set("ZABLOKOWANA (brak wody!)")
                self.s_lbls["pump"].config(fg=RED)
            else:
                self.s_vars["pump"].set(f"OFF (ostatnio: {reason})")
                self.s_lbls["pump"].config(fg=FG)
            self._append_log(f"[POMPKA] active={act} sec={sec} reason={reason}", "pump" if act else "fsm")

        elif t == "btn":
            sw1 = data.get("sw1", False)
            sw2 = data.get("sw2", False)
            act = data.get("action", "")
            self.info_vars["btn"].set(f"SW1={'WCISNIETY' if sw1 else '0'} | SW2={'WCISNIETY' if sw2 else '0'} ({act})")

        elif t == "cam":
            ok = data.get("ok", False)
            st = data.get("status", "")
            b = data.get("bytes", 0)
            ip = data.get("ip", "")
            rem = data.get("remSec", 0)
            url = data.get("url", "")
            self._append_log(f"[KAMERA] ok={ok} status={st} bytes={b} ip={ip} rem={rem}s {url}", "sens" if ok else "err")

    def _process_queue(self):
        try:
            while True:
                kind, a, b = self.rx_queue.get_nowait()
                if kind == "conn":
                    self._set_conn_ui(a, b)
                elif kind == "log":
                    self._append_log(a, b)
                elif kind == "pio_done":
                    self._on_pio_done(a, b)
                elif kind == "line":
                    if a.startswith("@DBG|"):
                        raw_json = a[5:]
                        if not self.hide_raw_dbg_var.get():
                            self._append_log(a, "tx")
                        try:
                            self._handle_dbg(json.loads(raw_json))
                        except Exception:
                            self._append_log(a, "err")
                    elif a.strip():
                        tag = "err" if ("BŁĄD" in a or "Blad" in a or "fail" in a.lower()) else None
                        self._append_log(a, tag)
        except queue.Empty:
            pass
        self.after(60, self._process_queue)

    def _on_close(self):
        self.want_connected = False
        self.stop_evt.set()
        self._close_serial()
        if self.log_file is not None:
            try:
                self.log_file.close()
            except Exception:
                pass
            self.log_file = None
        self.destroy()


if __name__ == "__main__":
    app = SwgtDebugApp()
    app.mainloop()
