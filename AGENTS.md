# KSS live editing workflow

The user explicitly requested direct changes to the existing live KSS project at
`http://kss.airlinkcom.online`.

- Do not push changes to GitHub, create tags or publish releases unless the user
  explicitly requests that again. Earlier release-publishing requests do not
  authorize publication of future changes.
- Use the existing live server for authorized deployments. Keep local source
  changes and tests, then apply the intended changes through authenticated server
  access, with a backup of affected live files and verification afterward.
- Preserve live databases, accounts, balances, credentials and unrelated features.
  The local preview database is not the production database.
- If direct access is unavailable, report the concrete blocker and request the
  necessary connection. Do not substitute a GitHub release for direct deployment.
- A reachable website is not an authenticated editing connection. Do not claim
  that a change is live until the live site has been verified.
