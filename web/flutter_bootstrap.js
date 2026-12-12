{{flutter_js}}
{{flutter_build_config}}

// Flutter's default bootstrap plus one setting. GitHub Pages can't send the
// COOP/COEP headers the Wasm renderer needs for multi-threading, so it runs
// single-threaded there and would warn about it on every load.
_flutter.loader.load({
  config: {
    suppressMultithreadingWarning: true,
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
