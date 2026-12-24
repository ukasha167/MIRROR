package dev.mirror.helper;

/** Entry point. helper/README.md lists the commands. */
public final class Main {
    /** Runs in the process that start launches. */
    static final String DAEMON = "daemon";

    private Main() {}

    public static void main(String... args) {
        String command = args.length == 1 ? args[0] : "";
        HelperFiles files = new HelperFiles(HelperFiles.DEFAULT_DIRECTORY);
        int exit = 0;
        try {
            if (command.equals(DAEMON)) new Daemon(files).run();
            else System.out.println(run(new Commands(files), command));
        } catch (Exception e) {
            exit = 1;
            System.out.println(command.equals(DAEMON) ? Commands.errorLine(e)
                : "{\"error\":" + Status.quote(Commands.message(e)) + "}");
        }
        System.out.flush();
        // Android leaves threads behind that would keep the process alive.
        System.exit(exit);
    }

    private static String run(Commands commands, String command) throws Exception {
        switch (command) {
            case "start": return commands.start();
            case "status": return commands.status();
            case "stop": return commands.stop();
            case "forget": return commands.forget();
            case "look": return commands.look();
            default: throw new IllegalArgumentException("Expected one of: start, status, stop, forget, look.");
        }
    }
}
