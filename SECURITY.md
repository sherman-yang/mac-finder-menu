# Security

Fixes go into the newest version on `main`.

Please report a security problem privately: on the
[Security page](https://github.com/sherman-yang/mac-finder-menu/security), choose
**Report a vulnerability**. Do not open a public issue for it.

Worth knowing when you look for problems: the Finder extension is sandboxed, but
the host app and the menu item scripts run with your normal user rights. The
extension passes a click to the host app as a file in
`~/Library/Application Support/AFSCFinderMenu/spool/`.
