package dev.mirror.helper;

/** What decides who plays the sound, the phone or the Mac. Every call may take some ms. */
interface PhoneSound {
    /** False when this Android version cannot give the sound back while it is recorded. */
    boolean canSwitch();

    boolean isLocked();

    /** Calls changed on any thread after the phone got locked or unlocked. The result ends that. */
    Runnable watchLock(Runnable changed);

    /** Calls touched once, on any thread, at the next touch of the phone's own screen. The result ends the wait. */
    Runnable awaitTouch(Runnable touched);

    /** Pauses what plays through this app's media session, or through any when it is null. Returns when that had time to act, true if something played. */
    boolean pause(String packageName);

    /** Lets this app's player go on. */
    void play(String packageName);

    /** The Linux user that the app runs as. */
    int uid(String packageName);
}
