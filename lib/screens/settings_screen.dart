import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';

/// Settings screen for configuring the MCP server URL and model path.
class SettingsScreen extends StatefulWidget {
  final String mcpServerUrl;
  final String? mcpApiKey;
  final String modelPath;
  final bool isModelLoaded;
  final bool isConnected;
  final Function(String mcpUrl, String? mcpApiKey, String modelPath) onSave;

  const SettingsScreen({
    super.key,
    required this.mcpServerUrl,
    this.mcpApiKey,
    required this.modelPath,
    required this.isModelLoaded,
    required this.isConnected,
    required this.onSave,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _mcpUrlController;
  late TextEditingController _mcpApiKeyController;
  late TextEditingController _modelPathController;

  @override
  void initState() {
    super.initState();
    _mcpUrlController = TextEditingController(text: widget.mcpServerUrl);
    _mcpApiKeyController = TextEditingController(text: widget.mcpApiKey);
    _modelPathController = TextEditingController(text: widget.modelPath);
  }

  @override
  void dispose() {
    _mcpUrlController.dispose();
    _mcpApiKeyController.dispose();
    _modelPathController.dispose();
    super.dispose();
  }

  Future<void> _pickModelFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      dialogTitle: 'Select GGUF Model File',
    );

    if (result != null && result.files.single.path != null) {
      setState(() {
        _modelPathController.text = result.files.single.path!;
      });
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mcp_server_url', _mcpUrlController.text);
    await prefs.setString('mcp_api_key', _mcpApiKeyController.text);
    await prefs.setString('model_path', _modelPathController.text);

    widget.onSave(
      _mcpUrlController.text,
      _mcpApiKeyController.text.isEmpty ? null : _mcpApiKeyController.text,
      _modelPathController.text,
    );

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Model section
          Text(
            'LLM Model',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _modelPathController,
                  decoration: InputDecoration(
                    labelText: 'Model Path (.gguf)',
                    hintText: '/path/to/model.gguf',
                    border: const OutlineInputBorder(),
                    suffixIcon: widget.isModelLoaded
                        ? const Icon(Icons.check_circle, color: Colors.green)
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _pickModelFile,
                icon: const Icon(Icons.folder_open),
                tooltip: 'Browse',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Recommended: Instruction-tuned models optimized for function '
            'calling (e.g., Mistral-7B-Instruct-v0.3.Q4_K_M.gguf, '
            'Hermes-2-Pro-Llama-3)',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
          ),
          const SizedBox(height: 24),

          // MCP Server section
          Text(
            'MCP Server',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _mcpUrlController,
            decoration: InputDecoration(
              labelText: 'Server URL',
              hintText: 'http://localhost:3000/mcp',
              border: const OutlineInputBorder(),
              suffixIcon: widget.isConnected
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : null,
            ),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _mcpApiKeyController,
            decoration: const InputDecoration(
              labelText: 'API Key / Token (Optional)',
              hintText: 'Enter your API key or token',
              border: OutlineInputBorder(),
            ),
            obscureText: true,
          ),
          const SizedBox(height: 8),
          Text(
            'The URL of your MCP-compatible server endpoint. '
            'Supports HTTP with SSE transport.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
          ),
          const SizedBox(height: 24),

          // Info section
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'About',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'This app uses a local LLM (via flutter_llama) to reason '
                    'and decide when to call external tools. Tools are provided '
                    'by an MCP (Model Context Protocol) server.\n\n'
                    'The app follows the ReAct pattern: the LLM thinks about '
                    'the user request, decides if a tool is needed, calls it, '
                    'and synthesizes the result into a natural response.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
