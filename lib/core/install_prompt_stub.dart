/// Non-web: the native app is already installed.
bool get isIosSafari => false;
bool get isStandalonePwa => true;
bool get canPromptInstall => false;
Future<bool> promptInstall() async => false;
