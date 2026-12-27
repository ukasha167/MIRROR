package dev.mirror.helper;

import android.content.Context;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraManager;
import dev.mirror.link.LinkMessages.QuickControl;
import dev.mirror.link.LinkMessages.QuickSettingsState;
import java.io.IOException;
import java.util.concurrent.Executor;

/**
 * Reads and changes Android's quick settings as the shell user. Each control fails independently
 * so one unavailable sensor never blocks the rest.
 */
final class AndroidControls implements PhoneControls {
    private static final int STREAM_MUSIC = 3;
    private static final int DEFAULT_VOLUME_SPAN = 15;

    private final SystemCommand command;
    private CameraManager cameras;
    private String flashCamera;
    private boolean flashChecked;
    private volatile int torchState = UNKNOWN;
    private int volumeMin;
    private int volumeSpan = DEFAULT_VOLUME_SPAN;
    /** Android counts brightness as its own slider does. Older versions know only the setting from 0 to 255. */
    private boolean hasSlider;

    AndroidControls(SystemCommand command) {
        this.command = command;
    }

    @Override
    public synchronized QuickSettingsState read() {
        int wifi = readPart("Wi-Fi", () -> QuickSettingsText.wifiEnabled(command.run("/system/bin/cmd", "wifi", "status")));
        int bluetooth = readPart("Bluetooth", () -> QuickSettingsText.flag(
            command.run("/system/bin/cmd", "settings", "get", "global", "bluetooth_on")));
        int dnd = readPart("Do Not Disturb", () -> QuickSettingsText.flag(
            command.run("/system/bin/cmd", "settings", "get", "global", "zen_mode")));
        int flashlight = readFlashlight();
        int brightness = readPart("brightness", this::readBrightness);
        int volume = readPart("volume", this::readVolume);
        return new QuickSettingsState(wifi, bluetooth, dnd, flashlight, brightness, volume);
    }

    @Override
    public synchronized void set(QuickControl control, int value) {
        try {
            switch (control) {
                case WIFI:
                    command.run("/system/bin/cmd", "wifi", "set-wifi-enabled", value == ON ? "enabled" : "disabled");
                    break;
                case BLUETOOTH:
                    command.run("/system/bin/cmd", "bluetooth_manager", value == ON ? "enable" : "disable");
                    break;
                case DO_NOT_DISTURB:
                    command.run("/system/bin/cmd", "notification", "set_dnd", value == ON ? "on" : "off");
                    break;
                case FLASHLIGHT:
                    setFlashlight(value == ON);
                    break;
                case BRIGHTNESS:
                    if (hasSlider) {
                        command.run("/system/bin/cmd", "display", "set-brightness", Integer.toString(value), "--unit", "percentage");
                    } else {
                        command.run("/system/bin/cmd", "settings", "put", "system", "screen_brightness",
                            Integer.toString(QuickSettingsText.brightnessRaw(value)));
                    }
                    break;
                case VOLUME:
                    int step = QuickSettingsText.volumeStep(value, volumeMin, volumeSpan);
                    // Android 17 answers "media_session volume --set" and changes nothing. Older versions lack this one.
                    String answer = command.run("/system/bin/cmd", "audio", "set-volume", Integer.toString(STREAM_MUSIC), Integer.toString(step));
                    if (answer.contains("setStreamVolume")) break;
                    command.run("/system/bin/cmd", "media_session", "volume", "--stream", Integer.toString(STREAM_MUSIC),
                        "--set", Integer.toString(step));
                    break;
            }
        } catch (IOException | RuntimeException e) {
            Trace.log("Failed to set quick setting " + control, e);
        }
    }

    private interface Reader {
        int read() throws IOException;
    }

    private static int readPart(String name, Reader reader) {
        try {
            return reader.read();
        } catch (IOException | RuntimeException e) {
            Trace.log("No quick setting " + name, e);
            return UNKNOWN;
        }
    }

    private int readBrightness() throws IOException {
        int percent = QuickSettingsText.sliderPercent(
            command.run("/system/bin/cmd", "display", "get-brightness", "--id", "0", "--unit", "percentage"));
        hasSlider = percent != UNKNOWN;
        if (hasSlider) return percent;
        return QuickSettingsText.brightnessPercent(command.run("/system/bin/cmd", "settings", "get", "system", "screen_brightness"));
    }

    private int readVolume() throws IOException {
        String output = command.run("/system/bin/cmd", "media_session", "volume", "--stream", Integer.toString(STREAM_MUSIC), "--get");
        int[] range = QuickSettingsText.volumeRange(output);
        if (range == null) return UNKNOWN;
        volumeSpan = range[1];
        volumeMin = range[2];
        return Math.round(range[0] * 100f / range[1]);
    }

    private int readFlashlight() {
        ensureCamera();
        return flashCamera == null ? UNKNOWN : torchState;
    }

    private void setFlashlight(boolean on) {
        ensureCamera();
        if (cameras == null || flashCamera == null) return;
        try {
            cameras.setTorchMode(flashCamera, on);
            torchState = on ? ON : OFF;
        } catch (CameraAccessException | RuntimeException e) {
            Trace.log("No flashlight change", e);
        }
    }

    private void ensureCamera() {
        if (flashChecked) return;
        flashChecked = true;
        try {
            Context context = AppLooks.systemContext();
            CameraManager manager = context.getSystemService(CameraManager.class);
            if (manager == null) return;
            String found = findFlashCamera(manager);
            if (found == null) return;
            cameras = manager;
            flashCamera = found;
            torchState = OFF;
            Executor direct = Runnable::run;
            manager.registerTorchCallback(direct, new CameraManager.TorchCallback() {
                @Override
                public void onTorchModeChanged(String cameraId, boolean enabled) {
                    if (found.equals(cameraId)) torchState = enabled ? ON : OFF;
                }

                @Override
                public void onTorchModeUnavailable(String cameraId) {
                    if (found.equals(cameraId)) torchState = UNKNOWN;
                }
            });
        } catch (ReflectiveOperationException | CameraAccessException | RuntimeException e) {
            Trace.log("No flashlight access", e);
        }
    }

    private static String findFlashCamera(CameraManager manager) throws CameraAccessException {
        String fallback = null;
        for (String id : manager.getCameraIdList()) {
            CameraCharacteristics info = manager.getCameraCharacteristics(id);
            Boolean hasFlash = info.get(CameraCharacteristics.FLASH_INFO_AVAILABLE);
            if (!Boolean.TRUE.equals(hasFlash)) continue;
            Integer facing = info.get(CameraCharacteristics.LENS_FACING);
            if (facing != null && facing == CameraCharacteristics.LENS_FACING_BACK) return id;
            if (fallback == null) fallback = id;
        }
        return fallback;
    }
}
