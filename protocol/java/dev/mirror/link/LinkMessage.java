package dev.mirror.link;

/** One message. The classes in {@link LinkMessages} are generated. */
public interface LinkMessage {
    LinkMessages.Type type();

    void write(PayloadWriter writer) throws LinkException;

    /** The whole frame, header included, ready to send. */
    default byte[] frame() throws LinkException {
        PayloadWriter writer = new PayloadWriter(type());
        write(writer);
        return writer.finish();
    }
}
