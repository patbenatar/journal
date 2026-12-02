# A persistent (not browser-session) cookie: iOS can drop session cookies when
# a home-screen web app is killed, which would sign the user out constantly.
Rails.application.config.session_store :cookie_store, key: "_journal_session", expire_after: 1.year
