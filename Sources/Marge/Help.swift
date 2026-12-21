import Foundation

/// `Marge --help`.
enum Help {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        guard let short, let build else { return "development build" }
        return "\(short) (build \(build))"
    }

    static var text: String {
        """
        Marge \(version)
        A menu bar app that watches your GitHub pull requests.

        Usage:
          Marge                    Run the app.
          Marge --sample           Run the app with sample data instead of GitHub.
          Marge --dump             Print one live snapshot as text and exit.
          Marge --snapshot FILE    Render the menu with sample data to a PNG and exit.
          Marge --help             Show this text.

        Environment variables for testing:
          MARGE_SAMPLE=1               Use sample data.
          MARGE_DEBUG=1                Print window geometry and other diagnostics.
          MARGE_DELAY=<seconds>        Delay sample data, to open the menu before it arrives.
          MARGE_BUDGET=<points>        With sample data, report this many API points left.
          MARGE_RUNNERS_TOKEN=<token>  Use this token for GitHub's runner list, instead of the sealed one.
          MARGE_AUTO_OPEN=1[,4]        Click the status item after each delay: open, then close.
          MARGE_AUTO_CLICK=1[,4]       Like MARGE_AUTO_OPEN, with mouse events the click monitor sees.
          MARGE_AUTO_CLICK_AT=2:40,80  Click inside the open list window, x,y points from its top-left.
          MARGE_AUTO_DRAG_AT=2:40,80->40,140  Press, drag, and release inside the open list window.
          MARGE_CLICK_SNAPSHOT=PREFIX  Write PREFIX-<n>.png of the list window before each such click.
          MARGE_DRY_OPEN=1             Print the URL a click would open instead of opening it.
          MARGE_AUTO_DETACH=1          Open the floating panel at launch.
          MARGE_AUTO_DOCK=<seconds>    Dock the floating panel after a delay.
          MARGE_AUTO_SETTINGS=1        Open Settings one second after the menu shows.
          MARGE_PRESENCE=<mode>        menuBar, dock, or both, for this run only.
          MARGE_IDLE_AFTER=<seconds>   Count you as idle after this long, instead of 5 minutes.
          MARGE_AUTO_FLEET_TOGGLE=<s>  With sample data, open or close the fleet block after a delay.
          MARGE_SAMPLE_FLEET_DOWN=1    With sample data, show a fleet with one VM stopped for 23 hours.
          MARGE_SAMPLE_FLEET_SPARE=1   With sample data, show this Mac as a spare fleet host.
          MARGE_TEST_NOTIFICATION=1    Post a sample notification at launch (bundled app only).
          MARGE_PANEL_SNAPSHOT=FILE    Write the floating panel's content to a PNG after it settles.
          MARGE_SETTINGS_SNAPSHOT=FILE Write the Settings window's content to a PNG after it opens.
          MARGE_MENUBAR_SNAPSHOT=FILE  Write the live menu bar item to FILE and FILE-dark after 3 seconds.

        Variables for --snapshot:
          MARGE_DETACHED=1             Render the floating panel variant.
          MARGE_EMPTY=1                Render the state with no pull requests.
          MARGE_SETTINGS=1             Render Settings instead of the menu.
          MARGE_SETTINGS_HEIGHT=<pt>   Render Settings this tall, to show a pane that scrolls.
          MARGE_TOOLTIP=<prefix>       Force the first tooltip whose text starts with the prefix.
        """
    }
}
