package dev.mirror.helper;

import android.content.AttributionSource;
import android.content.Context;
import android.content.ContextWrapper;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioPlaybackConfiguration;
import android.media.AudioRecord;
import android.media.AudioTrack;
import java.util.function.Consumer;

/**
 * Calls through AudioManager's call redirection, which the shell user may use (CALL_AUDIO_INTERCEPTION). It works for
 * apps that call over the network and, where the phone's sound chip allows it, for the mobile network. Tried on
 * Android 17: a call that runs already moves over in 0.3 s, and goes back to the phone on release.
 */
final class AndroidCallSound implements CallSound {
    private static final String SHELL = "com.android.shell";
    private static final String TELECOM = "com.android.internal.telecom.ITelecomService";
    private static final int RATE = 16_000;
    /** 20 ms of 16-bit samples. */
    private static final int PIECE_BYTES = RATE / 50 * 2;

    private AudioManager audio;

    @Override
    public State state() {
        switch (audio().getMode()) {
            case AudioManager.MODE_RINGTONE:
                return State.RINGING;
            case AudioManager.MODE_IN_CALL:
            case AudioManager.MODE_IN_COMMUNICATION:
                return State.TALKING;
            default:
                return State.NONE;
        }
    }

    @Override
    public void silence() {
        SessionScreen.guarded("Telecom does not silence its ringer", () -> telecom("silenceRinger"));
        for (AudioPlaybackConfiguration player : audio().getActivePlaybackConfigurations()) {
            if (player.getAudioAttributes().getUsage() != AudioAttributes.USAGE_NOTIFICATION_RINGTONE) continue;
            // The volume of this one player. The next call has a new one.
            SessionScreen.guarded("An app's ringtone goes on", () -> {
                Object proxy = Hidden.call(player, "getPlayerProxy");
                if (proxy != null) Hidden.call(proxy, "setVolume", new Class<?>[] {float.class}, 0f);
            });
        }
    }

    @Override
    public void acceptRinging() {
        telecom("acceptRingingCall");
    }

    @Override
    public void endCall() {
        telecom("endCall");
    }

    private static void telecom(String method) {
        Hidden.call(AndroidService.find("telecom", TELECOM), method, new Class<?>[] {String.class}, SHELL);
    }

    @Override
    public Voices open(Consumer<byte[]> heard) {
        AudioRecord caller = (AudioRecord) Hidden.call(audio(), "getCallDownlinkExtractionAudioRecord",
            new Class<?>[] {AudioFormat.class}, format(AudioFormat.CHANNEL_IN_MONO));
        AudioTrack mac;
        try {
            mac = (AudioTrack) Hidden.call(audio(), "getCallUplinkInjectionAudioTrack",
                new Class<?>[] {AudioFormat.class}, format(AudioFormat.CHANNEL_OUT_MONO));
        } catch (RuntimeException e) {
            caller.release();
            throw e;
        }
        return new OpenVoices(caller, mac, heard);
    }

    private static AudioFormat format(int channel) {
        return new AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE).setChannelMask(channel).build();
    }

    private static final class OpenVoices implements Voices {
        private final AudioRecord caller;
        private final AudioTrack mac;
        private boolean closed;

        OpenVoices(AudioRecord caller, AudioTrack mac, Consumer<byte[]> heard) {
            this.caller = caller;
            this.mac = mac;
            caller.startRecording();
            mac.play();
            Threads.start("caller", () -> listen(heard));
        }

        private void listen(Consumer<byte[]> heard) {
            while (true) {
                byte[] piece = new byte[PIECE_BYTES];
                int count = caller.read(piece, 0, piece.length);
                if (count < piece.length) break;
                heard.accept(piece);
            }
            // Only this thread frees it: a release during read() would take the memory away under it.
            caller.release();
        }

        @Override
        public synchronized void say(byte[] pcm) {
            if (!closed) mac.write(pcm, 0, pcm.length, AudioTrack.WRITE_NON_BLOCKING);
        }

        @Override
        public synchronized void close() {
            if (closed) return;
            closed = true;
            caller.stop();
            mac.release();
        }
    }

    private synchronized AudioManager audio() {
        if (audio == null) {
            try {
                audio = AudioManager.class.getConstructor(Context.class).newInstance(new ShellContext(AppLooks.systemContext()));
            } catch (ReflectiveOperationException e) {
                throw new UnsupportedOperationException("No AudioManager: " + e, e);
            }
        }
        return audio;
    }

    /** Android checks that the package belongs to the user who asks, and the system context names "android". */
    private static final class ShellContext extends ContextWrapper {
        ShellContext(Context system) {
            super(system);
        }

        @Override
        public String getPackageName() {
            return SHELL;
        }

        @Override
        public String getOpPackageName() {
            return SHELL;
        }

        @Override
        public AttributionSource getAttributionSource() {
            return new AttributionSource.Builder(android.os.Process.myUid()).setPackageName(SHELL).build();
        }

        @Override
        public Context getApplicationContext() {
            return this;
        }
    }
}
