"""Split an iTerm2 session to the right with a Web Browser profile and load a URL.

Usage: iterm-browser-open.py <url> <profile> <session-id>

An empty or unknown session id splits the focused session. Run it through
bin/iterm-browser-open, which supplies the iterm2 package via uv.
"""

import sys

import iterm2


def main(argv):
    url, profile, session_id = argv[1:4]
    errors = []

    async def run(connection):
        try:
            app = await iterm2.async_get_app(connection)
            session = app.get_session_by_id(session_id) if session_id else None
            if session is None:
                window = app.current_terminal_window
                session = window.current_tab.current_session if window else None
            if session is None:
                raise RuntimeError("no iTerm2 session to split")
            browser = await session.async_split_pane(vertical=True, profile=profile)
            try:
                await browser.async_load_url(url)
            except Exception:
                await browser.async_close(force=True)  # don't leave a blank pane
                raise
        except Exception as e:  # report any API failure to the caller
            errors.append(e)

    try:
        iterm2.run_until_complete(run)
    except Exception as e:  # connection failures
        errors.append(e)

    if errors:
        print(
            f"iterm-browser-open: {errors[0]}\n"
            f"Check that a Web Browser profile named '{profile}' exists and the "
            "Python API is enabled (Settings > General > Magic).",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
