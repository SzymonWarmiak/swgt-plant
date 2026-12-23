#ifndef CAM_DRIVER_H
#define CAM_DRIVER_H

#include <Arduino.h>
#include <esp_camera.h>

bool initCamera();
void deinitCamera();
bool isCameraReady();
void setFlashLed(bool on);
bool isFlashLedOn();
camera_fb_t* acquireCameraFrame(uint32_t timeoutMs = 1500);
void releaseCameraFrame(camera_fb_t* fb);

#endif
