package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AnswerCall;
import dev.mirror.link.LinkMessages.CallAction;
import dev.mirror.link.LinkMessages.CallCommand;
import dev.mirror.link.LinkMessages.CallPhase;
import dev.mirror.link.LinkMessages.CallState;
import dev.mirror.link.LinkMessages.CallerVoice;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.HangUpCall;
import dev.mirror.link.LinkMessages.MacVoice;
import dev.mirror.link.LinkMessages.MediaAction;
import java.util.ArrayList;
import java.util.List;

/** Calls that the user takes on the Mac. */
public final class MacCallTest {
    private static final class Mac implements ControlLink {
        final List<CallPhase> phases = new ArrayList<>();
        int voices;

        @Override
        public void send(LinkMessage message) {
            if (message instanceof CallState) phases.add(((CallState) message).phase);
            if (message instanceof CallerVoice) voices++;
        }

        @Override public void fail(ErrorCode code, String detail) {}
        @Override public void close() {}
    }

    private static final class App implements ContinuityPhone {
        final List<String> log = new ArrayList<>();

        @Override public void listen(Events events) {}
        @Override public void sync() {}
        @Override public void reply(String key, String text) {}
        @Override public void invokeAction(String key, int index) {}
        @Override public void dismiss(String key) {}
        @Override public void open(String key, int display) {}
        @Override public void mediaCommand(MediaAction action) {}
        @Override public void seekMedia(long positionMs) {}
        @Override public void callCommand(String key, CallAction action) { log.add(action + " " + key); }
        @Override public void answerCall(String key) { log.add("answer " + key); }
        @Override public void hangUp(String key) { log.add("hangUp " + key); }
    }

    private static final class Bench {
        final App app = new App();
        final FakeCallSound sound = new FakeCallSound();
        final FakeTimers timers = new FakeTimers();
        final Mac mac = new Mac();
        final Continuity relay = new Continuity(app, sound, Runnable::run, timers);

        void talk() {
            sound.state = CallSound.State.RINGING;
            assert relay.handle(mac, new AnswerCall("c")) == null;
            sound.state = CallSound.State.TALKING;
            timers.advance(MacCall.LOOK_MS);
        }
    }

    public static void silenceReachesTheRingerAndTheApp() {
        Bench bench = new Bench();
        bench.relay.handle(bench.mac, new CallCommand("c", CallAction.SILENCE));
        bench.relay.handle(bench.mac, new CallCommand("c", CallAction.DECLINE));
        assert bench.sound.log.equals(List.of("silence")) : bench.sound.log;
        assert bench.app.log.equals(List.of("SILENCE c", "DECLINE c")) : bench.app.log;
    }

    public static void carriesBothVoicesUntilTheCallEnds() {
        Bench bench = new Bench();
        bench.talk();
        assert bench.app.log.equals(List.of("answer c")) : bench.app.log;
        bench.sound.heard.accept(new byte[640]);
        assert bench.mac.voices == 1;
        assert bench.relay.handle(bench.mac, new MacVoice(new byte[640])) == null;
        bench.sound.state = CallSound.State.NONE;
        bench.timers.advance(MacCall.LOOK_MS);
        assert bench.sound.log.equals(List.of("open", "say 640", "close")) : bench.sound.log;
        assert bench.mac.phases.equals(List.of(CallPhase.CONNECTING, CallPhase.TALKING, CallPhase.ENDED)) : bench.mac.phases;
        assert bench.timers.pending() == 0 : "it still looks after the call";
    }

    public static void asksTelecomOnceWhenTheAppDoesNotAnswer() {
        Bench bench = new Bench();
        bench.sound.state = CallSound.State.RINGING;
        bench.relay.handle(bench.mac, new AnswerCall("c"));
        bench.timers.advance(MacCall.GIVE_UP_MS + MacCall.LOOK_MS);
        assert bench.sound.log.equals(List.of("accept")) : bench.sound.log;
        assert bench.mac.phases.equals(List.of(CallPhase.CONNECTING, CallPhase.FAILED)) : bench.mac.phases;
    }

    public static void aPhoneThatKeepsItsSoundIsAFailure() {
        Bench bench = new Bench();
        bench.sound.refuses = true;
        bench.talk();
        assert bench.mac.phases.equals(List.of(CallPhase.CONNECTING, CallPhase.FAILED)) : bench.mac.phases;
        assert bench.timers.pending() == 0;
    }

    public static void aNewConnectionKeepsTheCall() {
        Bench bench = new Bench();
        bench.talk();
        Mac second = new Mac();
        bench.relay.handle(second, new AnswerCall("c"));
        bench.relay.lost(bench.mac);
        bench.timers.advance(MacCall.LOST_MS + 1);
        bench.sound.heard.accept(new byte[640]);
        assert second.voices == 1 && bench.sound.log.equals(List.of("open")) : bench.sound.log;
        assert second.phases.equals(List.of(CallPhase.TALKING)) : second.phases;
    }

    public static void theNextCallIsNotTheLastOne() {
        Bench bench = new Bench();
        bench.talk();
        // WhatsApp uses one key for all its calls.
        bench.sound.state = CallSound.State.RINGING;
        bench.relay.handle(bench.mac, new AnswerCall("c"));
        assert bench.sound.log.equals(List.of("open", "close")) : bench.sound.log;
        assert bench.app.log.equals(List.of("answer c", "answer c")) : bench.app.log;
    }

    public static void takesOverACallThatRunsAlready() {
        Bench bench = new Bench();
        bench.sound.state = CallSound.State.TALKING;
        bench.relay.handle(bench.mac, new AnswerCall("c"));
        assert bench.sound.log.equals(List.of("open")) && bench.app.log.isEmpty() : bench.sound.log + " " + bench.app.log;
    }

    public static void aLostMacGivesTheSoundBack() {
        Bench bench = new Bench();
        bench.talk();
        bench.relay.lost(bench.mac);
        bench.timers.advance(MacCall.LOST_MS - 1);
        assert bench.sound.log.equals(List.of("open"));
        bench.timers.advance(2);
        assert bench.sound.log.equals(List.of("open", "close")) : "the call goes on, on the phone: " + bench.sound.log;
    }

    public static void hangsUpThroughTelecomWhenTheAppDoesNot() {
        Bench bench = new Bench();
        bench.talk();
        bench.relay.handle(bench.mac, new HangUpCall("c"));
        assert bench.app.log.contains("hangUp c");
        bench.timers.advance(MacCall.ASK_TELECOM_MS);
        assert bench.sound.log.equals(List.of("open", "end")) : bench.sound.log;
    }

    public static void refusesHostileCalls() {
        Bench bench = new Bench();
        assert bench.relay.handle(bench.mac, new AnswerCall("")) != null;
        assert bench.relay.handle(bench.mac, new HangUpCall("")) != null;
        assert bench.relay.handle(bench.mac, new MacVoice(new byte[641])) != null;
        assert bench.relay.handle(bench.mac, new MacVoice(new byte[MacCall.MAX_VOICE_BYTES + 2])) != null;
    }
}
