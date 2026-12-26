package dev.mirror.helper;

import android.os.Parcel;
import android.os.Parcelable;
import java.util.Map;
import java.util.function.Consumer;

/**
 * Tells when an app asks for a fingerprint or a face. Android shows that question on the phone's own screen, also
 * for an app on another display. Read and tried on Android 17. A question for the PIN alone brings no news.
 */
final class AndroidConfirm {
    private static final String LISTENER = "android.hardware.biometrics.AuthenticationStateListener";
    private static final String STARTED = "android.hardware.biometrics.events.AuthenticationStartedInfo";
    /** An app asks. Others are the lock screen and Settings. */
    private static final int REASON_APP = 3;

    private AndroidConfirm() {}

    /** Calls asks on any thread. The result ends it. */
    static Runnable watch(Consumer<Boolean> asks) {
        Object service = AndroidService.find("auth", "android.hardware.biometrics.IAuthService");
        Class<?>[] types = {Hidden.type(LISTENER)};
        Consumer<Parcel> over = data -> asks.accept(false);
        Object listener = AndroidEvents.listener(LISTENER, () -> {}, Map.of(
            "onAuthenticationStarted", data -> asks.accept(reason(data) == REASON_APP),
            "onAuthenticationStopped", over, "onAuthenticationSucceeded", over, "onAuthenticationError", over));
        Hidden.call(service, "registerAuthenticationStateListener", types, listener);
        return () -> Hidden.call(service, "unregisterAuthenticationStateListener", types, listener);
    }

    private static int reason(Parcel data) {
        // A number that is 0 without the info comes first.
        if (data.readInt() == 0) return 0;
        try {
            Parcelable.Creator<?> creator = (Parcelable.Creator<?>) Hidden.type(STARTED).getField("CREATOR").get(null);
            return (int) Hidden.call(creator.createFromParcel(data), "getRequestReason");
        } catch (ReflectiveOperationException e) {
            throw new UnsupportedOperationException("This Android version has no " + STARTED + ".CREATOR.", e);
        }
    }
}
