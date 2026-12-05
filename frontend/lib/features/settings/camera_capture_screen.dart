import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';

class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({super.key});

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen> {
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  CameraController? _controller;
  bool _initializing = true;
  bool _capturing = false;
  bool _permissionDenied = false;
  bool _permanentlyDenied = false;
  String? _error;
  Uint8List? _capturedBytes;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _permissionDenied = false;
      _permanentlyDenied = false;
      _error = null;
    });

    if (!kIsWeb) {
      try {
        final status = await Permission.camera.request();
        if (!status.isGranted && !status.isLimited) {
          if (mounted) {
            setState(() {
              _initializing = false;
              _permissionDenied = true;
              _permanentlyDenied = status.isPermanentlyDenied;
            });
          }
          return;
        }
      } on PlatformException {
        // Proceed to camera initialization; plugin will report if unavailable.
      } on UnimplementedError {
        // Desktop test/platform without permission_handler implementation.
      }
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _initializing = false;
            _error = AppStrings.cameraUnavailable;
          });
        }
        return;
      }
      final frontIndex = cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      _cameras = cameras;
      _cameraIndex = frontIndex != -1 ? frontIndex : 0;
      await _startController(_cameras[_cameraIndex]);
    } on CameraException catch (e) {
      if (!mounted) {
        return;
      }
      final isDenied = e.code.toLowerCase().contains('access') ||
          e.code.toLowerCase().contains('permission');
      setState(() {
        _initializing = false;
        _permissionDenied = isDenied;
        _error = isDenied
            ? AppStrings.cameraPermissionDenied
            : (e.description ?? AppStrings.cameraUnavailable);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = AppStrings.cameraUnavailable;
        });
      }
    }
  }

  Future<void> _startController(CameraDescription description) async {
    final old = _controller;
    _controller = null;
    await old?.dispose();

    final controller = CameraController(
      description,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } on CameraException catch (e) {
      await controller.dispose();
      if (!mounted) {
        return;
      }
      final isDenied = e.code.toLowerCase().contains('access') ||
          e.code.toLowerCase().contains('permission');
      setState(() {
        _initializing = false;
        _permissionDenied = isDenied;
        _error = isDenied
            ? AppStrings.cameraPermissionDenied
            : (e.description ?? AppStrings.cameraUnavailable);
      });
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _capturing) {
      return;
    }
    setState(() => _initializing = true);
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _startController(_cameras[_cameraIndex]);
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _capturedBytes = bytes;
          _capturing = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _capturing = false;
          _error = AppStrings.cameraUnavailable;
        });
      }
    }
  }

  void _retake() {
    setState(() => _capturedBytes = null);
  }

  void _confirm() {
    final bytes = _capturedBytes;
    if (bytes == null) {
      return;
    }
    final dataUri = 'data:image/jpeg;base64,${base64Encode(bytes)}';
    Navigator.of(context).pop(dataUri);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text(AppStrings.takePhoto),
        actions: [
          if (_capturedBytes == null && _cameras.length > 1 && !_initializing)
            IconButton(
              tooltip: 'Switch camera',
              onPressed: _switchCamera,
              icon: const Icon(Icons.cameraswitch_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_capturedBytes != null) {
      return Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.memory(_capturedBytes!, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          Container(
            color: AppColors.mainSurface,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _retake,
                    icon: const Icon(Icons.refresh),
                    label: const Text(AppStrings.retake),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _confirm,
                    icon: const Icon(Icons.check),
                    label: const Text(AppStrings.usePhoto),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_initializing) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_permissionDenied || _error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Material(
            color: AppColors.mainSurface,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.no_photography_outlined,
                    color: AppColors.primary,
                    size: 48,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _permissionDenied
                        ? AppStrings.cameraPermissionDenied
                        : (_error ?? AppStrings.cameraUnavailable),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 18),
                  if (_permanentlyDenied)
                    FilledButton(
                      onPressed: openAppSettings,
                      child: const Text(AppStrings.openSettings),
                    )
                  else
                    FilledButton(
                      onPressed: _initCamera,
                      child: const Text(AppStrings.retry),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return Column(
      children: [
        Expanded(
          child: Center(
            child: CameraPreview(controller),
          ),
        ),
        Container(
          color: Colors.black87,
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Center(
            child: GestureDetector(
              onTap: _capturing ? null : _capture,
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                  color: _capturing ? Colors.white54 : AppColors.primary,
                ),
                child: const Icon(
                  Icons.camera_alt,
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
