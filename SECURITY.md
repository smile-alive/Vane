# Security

Vane installs a helper that runs as root, so security reports matter. Thank you for taking the time.

## Reporting a vulnerability

Report it privately through GitHub. Open the repository's **Security** tab and choose **Report a vulnerability**. Please don't open a public issue for a security problem.

Include what you found, the steps to reproduce it, the macOS version and Mac model, and the Vane commit you tested.

## Supported versions

Vane has no releases yet. We handle reports against the latest commit on `main`.

## Trust boundary

The helper `VaneHelper` is a launchd daemon that runs as root and writes fan settings to the SMC. It is the part where a flaw would matter most.

- **Who can connect.** The helper accepts an XPC connection only from a process whose code signature matches the app's identifier and the helper's own Team ID. Builds for distribution with `make release DEVELOPER_ID=1` also require a Developer ID certificate; local builds signed with Apple Development accept any certificate of the team. The app applies the same check to the helper. A helper without a Team ID refuses to run.
- **What a client can ask for.** A client can pick a fan mode or a custom speed, and nothing else. The helper checks every value. It rejects unknown modes and speeds that aren't positive, finite numbers, and it clamps speeds outside a fan's firmware limits.
- **What the helper writes.** The helper writes only fan mode and target speed keys. It takes control only of fans whose speed limits it can read. When it hands the fans back, it resets the mode key of every fan. It never writes any other SMC key.
- **Fail safe.** The helper returns the fans to macOS when its client goes away, when it is stopped or restarted, when it cannot read temperatures, when the hottest sensor reaches 95 °C, when the first write of a newly picked mode fails, and after three failed rounds of writes in a row.

Findings that let another process control the helper, write other SMC keys, or keep the fans under Vane's control when one of the conditions above holds are in scope.
