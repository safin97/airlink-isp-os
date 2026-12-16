# Restart AirLink services from Settings

Owners open **Settings → AirLink services** to see the current state of monitoring, the API/dashboard and alerts. Use the **Restart** button beside one service, or **Restart API, monitoring and alerts** to restart all three. Each action requires confirmation. These controls preserve device settings and saved data; they do not reboot the PC.

Restarting the API briefly disconnects the dashboard. The page reconnects and checks the specific request's result. “Requested” is not success: completion is reported only after the controller sees each selected service active with a new systemd invocation ID. This verifies process restart, not device connectivity or complete application health. A failure or unconfirmed result stays visible, and **Refresh status** reads the current service state without sending another restart.

The API restricts both status and restart operations to owners, including when another role has delegated Settings access. The controller accepts only the three fixed AirLink units. Requests are audited, duplicate request IDs do not run twice, and a second restart is rejected while one is pending. Both scheduling and execution use the shared maintenance lock and check application updates, PC-update recovery and pending system reboot state. Close an open **System terminal** before using these buttons because it holds the maintenance lock.

The action runs as a delayed systemd job so the HTTP response and audit can complete before the API stops. Restart job records are stored under `/var/lib/airlink-system/service-restarts/`. The controller itself, SSH, PostgreSQL, Redis and the OS are not restarted by these controls. Whole-PC restart remains in **Software Updates → Restart system**.

Local preview displays an unavailable message and cannot restart host services. Installing this feature on an existing appliance requires deploying the API, controller and rebuilt frontend, then restarting the API and controller to load the new actions. Local tests use simulated systemd responses; verify the new process IDs and dashboard reconnection on the appliance after deployment.
