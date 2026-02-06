import 'dart:async';
import 'package:flutter_llama/flutter_llama.dart';

/// Wraps the flutter_llama plugin for LLM inference.
///
/// Manages model lifecycle (load/unload) and provides generation methods
/// with support for grammar-constrained output.
class LlamaService {
  final FlutterLlama _llama = FlutterLlama.instance;
  bool _isModelLoaded = false;
  String? _currentModelPath;

  bool get isModelLoaded => _isModelLoaded;
  String? get currentModelPath => _currentModelPath;

  /// Loads a GGUF model with the specified configuration.
  Future<void> loadModel({
    required String modelPath,
    int contextSize = 4096,
    int nGpuLayers = -1,
    int nThreads = 4,
    int batchSize = 512,
  }) async {
    // Unload existing model if any
    if (_isModelLoaded) {
      await unloadModel();
    }

    final config = LlamaConfig(
      modelPath: modelPath,
      contextSize: contextSize,
      nGpuLayers: nGpuLayers,
      nThreads: nThreads,
      batchSize: batchSize,
      useGpu: true,
      verbose: false,
    );

    await _llama.loadModel(config);
    _isModelLoaded = true;
    _currentModelPath = modelPath;
  }

  /// Generates a complete response (blocking).
  ///
  /// [prompt] is the full formatted prompt including system message and history.
  /// [grammar] is an optional GBNF grammar string to constrain output.
  /// [stopSequences] are tokens that stop generation.
  Future<LlamaGenerationResult> generate({
    required String prompt,
    String? grammar,
    double temperature = 0.7,
    int maxTokens = 1024,
    double topP = 0.9,
    int topK = 40,
    double repeatPenalty = 1.1,
    List<String>? stopSequences,
  }) async {
    _ensureModelLoaded();

    final params = GenerationParams(
      prompt: prompt,
      temperature: temperature,
      maxTokens: maxTokens,
      topP: topP,
      topK: topK,
      repeatPenalty: repeatPenalty,
      stopSequences: stopSequences ?? ['</s>', '<|end|>', '<|eot_id|>'],
    );

    final response = await _llama.generate(params);
    return LlamaGenerationResult(
      text: response.text,
      tokensGenerated: response.tokensGenerated,
      tokensPerSecond: response.tokensPerSecond,
    );
  }

  /// Generates tokens as a stream for real-time UI updates.
  ///
  /// Yields individual tokens as they are generated.
  Stream<String> generateStream({
    required String prompt,
    String? grammar,
    double temperature = 0.7,
    int maxTokens = 1024,
    double topP = 0.9,
    int topK = 40,
    double repeatPenalty = 1.1,
    List<String>? stopSequences,
  }) {
    _ensureModelLoaded();

    final params = GenerationParams(
      prompt: prompt,
      temperature: temperature,
      maxTokens: maxTokens,
      topP: topP,
      topK: topK,
      repeatPenalty: repeatPenalty,
      stopSequences: stopSequences ?? ['</s>', '<|end|>', '<|eot_id|>'],
    );

    return _llama.generateStream(params);
  }

  /// Returns information about the loaded model.
  Future<Map<String, dynamic>?> getModelInfo() async {
    if (!_isModelLoaded) return null;
    return await _llama.getModelInfo();
  }

  /// Unloads the current model and frees resources.
  Future<void> unloadModel() async {
    if (_isModelLoaded) {
      await _llama.unloadModel();
      _isModelLoaded = false;
      _currentModelPath = null;
    }
  }

  void _ensureModelLoaded() {
    if (!_isModelLoaded) {
      throw LlamaServiceException('No model loaded. Call loadModel() first.');
    }
  }

  void dispose() {
    unloadModel();
  }
}

/// Result from a generation call.
class LlamaGenerationResult {
  final String text;
  final int tokensGenerated;
  final double tokensPerSecond;

  const LlamaGenerationResult({
    required this.text,
    required this.tokensGenerated,
    required this.tokensPerSecond,
  });
}

class LlamaServiceException implements Exception {
  final String message;
  const LlamaServiceException(this.message);

  @override
  String toString() => 'LlamaServiceException: $message';
}
