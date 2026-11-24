# Security

## Reporting a problem

Please report a security problem privately, not in a public issue.

On this repository's **Security** tab, choose **Report a vulnerability**. That opens a
report that stays private between you and the maintainer.

If that button is not there, open an issue that says only that you have a security report,
with no details, and the maintainer will arrange a private way to send it.

A good report says:

- what you found, and what someone could do with it
- the steps to see it
- the app's version and build number, from Settings, About (for example `0.1.0 34`), and
  the device's system version

Use made-up values in a report. Never include a real password, token or server address.

## What is covered

- The Apple TV, iPhone and Mac apps in this repository, and their extensions.
- The pairing service and its page (`pair-site/`).

A problem in Jellyfin, Seerr, a Live TV source or another project Remedia depends on
belongs with that project. It is covered here when the way Remedia uses that project is
what makes it a problem.

## What to expect

Remedia is maintained by one person. There is no bounty and no promised reply time. A fix
is made on `main` and ships in the next build. Older builds are not patched.
