#include "cam_stream_server.h"
#include "cam_driver.h"
#include <Arduino.h>
#include <esp_http_server.h>
#include <stdio.h>

static httpd_handle_t gServer = nullptr;

static const char* STREAM_CONTENT_TYPE = "multipart/x-mixed-replace;boundary=123456789000000000000987654321";
static const char* STREAM_BOUNDARY = "\r\n--123456789000000000000987654321\r\n";
static const char* STREAM_PART = "Content-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n";

static esp_err_t statusHandler(httpd_req_t* req) {
    httpd_resp_set_type(req, "application/json");
    httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
    String body = String("{\"ok\":true,\"camera\":") + (isCameraReady() ? "true" : "false") +
                  ",\"flash\":" + (isFlashLedOn() ? "true" : "false") + "}";
    return httpd_resp_send(req, body.c_str(), body.length());
}

static esp_err_t captureHandler(httpd_req_t* req) {
    camera_fb_t* fb = acquireCameraFrame(1500);
    if (fb == nullptr) {
        httpd_resp_send_500(req);
        return ESP_FAIL;
    }

    httpd_resp_set_type(req, "image/jpeg");
    httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
    httpd_resp_set_hdr(req, "Cache-Control", "no-store");
    esp_err_t res = httpd_resp_send(req, (const char*)fb->buf, fb->len);
    releaseCameraFrame(fb);
    return res;
}

static esp_err_t streamHandler(httpd_req_t* req) {
    char partBuf[96];
    esp_err_t res = httpd_resp_set_type(req, STREAM_CONTENT_TYPE);
    if (res != ESP_OK) {
        return res;
    }
    httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
    httpd_resp_set_hdr(req, "Cache-Control", "no-store");

    while (true) {
        camera_fb_t* fb = acquireCameraFrame(1000);
        if (fb == nullptr) {
            delay(50);
            continue;
        }

        size_t hlen = (size_t)snprintf(partBuf, sizeof(partBuf), STREAM_PART, (unsigned)fb->len);
        res = httpd_resp_send_chunk(req, STREAM_BOUNDARY, strlen(STREAM_BOUNDARY));
        if (res == ESP_OK) {
            res = httpd_resp_send_chunk(req, partBuf, hlen);
        }
        if (res == ESP_OK) {
            res = httpd_resp_send_chunk(req, (const char*)fb->buf, fb->len);
        }

        releaseCameraFrame(fb);

        if (res != ESP_OK) {
            break;
        }
        delay(80);
    }
    return res;
}

bool startCamStreamServer() {
    if (gServer != nullptr) {
        return true;
    }

    httpd_config_t config = HTTPD_DEFAULT_CONFIG();
    config.server_port = 80;
    config.max_open_sockets = 4;
    config.lru_purge_enable = true;
    config.stack_size = 6144;

    if (httpd_start(&gServer, &config) != ESP_OK) {
        Serial.println("HTTP: Nie udało się uruchomić serwera MJPEG.");
        gServer = nullptr;
        return false;
    }

    httpd_uri_t statusUri = {"/status", HTTP_GET, statusHandler, nullptr};
    httpd_uri_t captureUri = {"/capture", HTTP_GET, captureHandler, nullptr};
    httpd_uri_t streamUri = {"/stream", HTTP_GET, streamHandler, nullptr};

    httpd_register_uri_handler(gServer, &statusUri);
    httpd_register_uri_handler(gServer, &captureUri);
    httpd_register_uri_handler(gServer, &streamUri);

    Serial.println("HTTP: Serwer MJPEG aktywny (/stream, /capture, /status)");
    return true;
}

void stopCamStreamServer() {
    if (gServer != nullptr) {
        httpd_stop(gServer);
        gServer = nullptr;
    }
}

bool isCamStreamServerRunning() {
    return gServer != nullptr;
}
