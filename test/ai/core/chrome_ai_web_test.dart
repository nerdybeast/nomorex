@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:nomorex/features/ai/core/plugins/chrome_ai.dart';
import 'package:nomorex/features/ai/core/plugins/chrome_ai_web.dart';

/// A DOMException as the Prompt API rejects with.
JSObject _domException(String name, String message) =>
    (globalContext['DOMException']! as JSFunction).callAsConstructor<JSObject>(message.toJS, name.toJS);

JSPromise<JSAny?> _rejected(JSObject error) => (globalContext['Promise']! as JSObject).callMethod('reject'.toJS, error);

JSPromise<JSAny?> _resolved(JSAny? value) => (globalContext['Promise']! as JSObject).callMethod('resolve'.toJS, value);

/// Installs a fake `LanguageModel` whose `create()` rejects with
/// [createError], or whose session's `prompt()` rejects with [promptError].
void _fakeLanguageModel({JSObject? createError, JSObject? promptError}) {
  final session = JSObject();
  session['prompt'] = ((JSAny? _, JSAny? _) => _rejected(promptError!)).toJS;
  session['destroy'] = (() {}).toJS;
  final api = JSObject();
  api['create'] = ((JSAny? _) => createError != null ? _rejected(createError) : _resolved(session)).toJS;
  globalContext['LanguageModel'] = api;
}

/// Runs on both web compilers: `flutter test --platform chrome` (dart2js)
/// and with `--wasm` (dart2wasm), which wrap a caught JS error differently.
void main() {
  tearDown(() => globalContext.delete('LanguageModel'.toJS));

  test('a rejected prompt keeps its DOMException name and message', () async {
    _fakeLanguageModel(promptError: _domException('QuotaExceededError', 'The input is too large.'));
    await expectLater(
      BrowserChromeAi().prompt(prompt: 'hi'),
      throwsA(
        isA<ChromeAiException>()
            .having((e) => e.name, 'name', 'QuotaExceededError')
            .having((e) => e.message, 'message', 'The input is too large.'),
      ),
    );
  });

  test('a rejected session keeps its DOMException name', () async {
    _fakeLanguageModel(createError: _domException('NotAllowedError', 'No user gesture.'));
    await expectLater(
      BrowserChromeAi().prompt(prompt: 'hi'),
      throwsA(isA<ChromeAiException>().having((e) => e.name, 'name', 'NotAllowedError')),
    );
  });
}
