{{flutter_js}}
{{flutter_build_config}}

// Load WITHOUT Flutter's service-worker settings: the generated
// flutter_service_worker.js is a self-unregistering stub with no
// fetch handler, which breaks PWA installability. index.html and
// landing.html register our own /sw.js instead.
_flutter.loader.load();
