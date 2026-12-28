# DispatchPatch for Android

See the [project setup](../README.md) before starting the app. The default API URL uses the Android emulator host alias. Pass API_URL with --dart-define for a phone or port override.

* lib/domain defines the read model and display helpers.
* lib/data owns the Dio client.
* lib/application coordinates session state, refresh, failure and retry through Riverpod.
* lib/features contains role views. main.dart defines routes, navigation and shared Material components.
* test contains unit and widget checks. integration_test connects to the local API.
