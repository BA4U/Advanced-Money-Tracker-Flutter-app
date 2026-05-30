import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

final visionServiceProvider = Provider((ref) => VisionService());

class VisionService {
  final TextRecognizer _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

  Future<String> recognizeText(File imageFile) async {
    try {
      final InputImage inputImage = InputImage.fromFile(imageFile);
      final RecognizedText recognizedText = await _textRecognizer.processImage(inputImage);
      
      String text = recognizedText.text;
      
      // Basic cleanup
      text = text.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      
      return text;
    } catch (e) {
      return "Error recognizing text: $e";
    }
  }

  void dispose() {
    _textRecognizer.close();
  }
}
