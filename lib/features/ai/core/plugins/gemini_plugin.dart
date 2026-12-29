// Loaded with `deferred as` from cloud_plugins.dart.
import 'package:genkit/genkit.dart';
import 'package:genkit_google_genai/genkit_google_genai.dart';
// ignore: implementation_imports, the only way to ask how the plugin routes a model.
import 'package:genkit_google_genai/src/google_api_client.dart';

// Sends the key in the x-goog-api-key header, not the URL (#183).
GenkitPlugin plugin(String apiKey) => googleAI(apiKey: apiKey);

/// Whether the plugin calls [model] through generateContent. It sends other
/// names to Google's Interactions API, which browsers can't reach (no CORS).
bool callsGenerateContent(String model) => !GoogleGenAiPluginImpl(apiKey: '').usesInteractions(model);
