import 'dart:async';
import 'dart:io';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';

/// Wraps the llama_cpp_dart package for LLM inference.
///
/// Manages model lifecycle (load/unload) and provides generation methods.
/// Note: Sampling parameters (temperature, etc.) are currently fixed at load time
/// due to the architecture of the underlying package wrapper.
class LlamaService {
  LlamaParent? _llamaParent;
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
    // Set library path for iOS if not already set
    if (Platform.isIOS && Llama.libraryPath == null) {
      // Direct library path for iOS framework
      Llama.libraryPath = 'Llama.framework/llama';
      print('Setting Llama.libraryPath to: ${Llama.libraryPath}');
    }

    // Unload existing model if any
    if (_isModelLoaded) {
      await unloadModel();
    }

    final modelParams = ModelParams();
    modelParams.nGpuLayers = nGpuLayers;
    
    final contextParams = ContextParams();
    contextParams.nCtx = contextSize;
    contextParams.nBatch = batchSize;
    contextParams.nThreads = nThreads;
    contextParams.nPredict = -1; // Unlimited generation, controlled by stop sequences or caller

    final samplingParams = SamplerParams();
    samplingParams.temp = 0.7; // Default temperature
    samplingParams.topP = 0.9;
    samplingParams.topK = 40;

    final load = LlamaLoad(
      path: modelPath,
      modelParams: modelParams,
      contextParams: contextParams,
      samplingParams: samplingParams,
    );

    _llamaParent = LlamaParent(load);
    await _llamaParent!.init();
    
    _isModelLoaded = true;
    _currentModelPath = modelPath;
  }

  /// Generates a complete response (blocking).
  Future<LlamaGenerationResult> generate({
    required String prompt,
    String? grammar,
    double temperature = 0.7, // Currently ignored due to fixed sampler
    int maxTokens = 1024,
    double topP = 0.9, // Currently ignored
    int topK = 40, // Currently ignored
    double repeatPenalty = 1.1, // Currently ignored
    List<String>? stopSequences,
  }) async {
    _ensureModelLoaded();

    final buffer = StringBuffer();
    int tokensGenerated = 0;
    final startTime = DateTime.now();

    final completer = Completer<LlamaGenerationResult>();
    StreamSubscription? subscription;

    try {
      // We listen to the broadcast stream. 
      // Note: LlamaParent broadcasts all tokens. We assume single-user usage for now.
      subscription = _llamaParent!.stream.listen((text) {
        buffer.write(text); // Accumulate text (it comes as pieces)
        // Tokens are not counted explicitly in the stream, but we can approximate or just count chunks
        // Actually LlamaParent stream is distinct pieces.
        tokensGenerated++; 
      });

      // Send the prompt
      await _llamaParent!.sendPrompt(prompt);
      
      // Wait for completion
      // There is no direct "done" event in the stream, but LlamaParent has a `completions` stream.
    } catch (e) {
      completer.completeError(LlamaServiceException(e.toString()));
    }

    // We need to wait for completion.
    // LlamaParent exposes `completions` stream.
    final completionFuture = _llamaParent!.completions.firstWhere((event) => true); // Get next event
    
    final event = await completionFuture;
    await subscription?.cancel();

    if (!event.success) {
      throw LlamaServiceException(event.errorDetails ?? "Unknown error");
    }

    final duration = DateTime.now().difference(startTime);
    final tps = duration.inSeconds > 0 ? tokensGenerated / duration.inSeconds : 0.0;

    return LlamaGenerationResult(
      text: buffer.toString(),
      tokensGenerated: tokensGenerated,
      tokensPerSecond: tps,
    );
  }

  /// Generates tokens as a stream for real-time UI updates.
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
    
    // We can't easily change sampler params here.
    // Return the stream from LlamaParent.
    
    // Trigger generation
    _llamaParent!.sendPrompt(prompt);
    
    return _llamaParent!.stream;
  }

  /// Returns information about the loaded model.
  Future<Map<String, dynamic>?> getModelInfo() async {
    if (!_isModelLoaded) return null;
    return {
      'path': _currentModelPath,
      'loaded': true,
    };
  }

  /// Unloads the current model and frees resources.
  Future<void> unloadModel() async {
    if (_isModelLoaded && _llamaParent != null) {
      await _llamaParent!.dispose();
      _llamaParent = null;
      _isModelLoaded = false;
      _currentModelPath = null;
    }
  }

  void _ensureModelLoaded() {
    if (!_isModelLoaded || _llamaParent == null) {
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
