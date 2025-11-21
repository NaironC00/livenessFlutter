import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:vibration/vibration.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
  final frontCamera = cameras.firstWhere(
    (cam) => cam.lensDirection == CameraLensDirection.front,
  );
  runApp(MyApp(camera: frontCamera));
}

class MyApp extends StatelessWidget {
  final CameraDescription camera;
  const MyApp({super.key, required this.camera});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LivenessTest(camera: camera),
    );
  }
}

class OvalGuidePainter extends CustomPainter {
  final String currentAction;

  OvalGuidePainter({required this.currentAction});

  @override
  void paint(Canvas canvas, Size size) {
    final basePaint = Paint()
      ..color = const Color.fromARGB(93, 0, 0, 0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16;

    // Círculo base
    final cx = size.width / 2;
    final cy = size.height / 2;
    final radius = size.width / 2;

    canvas.drawCircle(Offset(cx, cy), radius, basePaint);

    final activePaint = Paint()
      ..color = Colors.yellow
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16;

    // Ángulo del arco (ahora 45 grados = pi/4)
    double startAngle = 0;
    // Cada sección del círculo tiene 45° = pi/4
    final sweep = pi / 4;

    // Ajuste de startAngle para centrar la sección
    switch (currentAction) {
      case "Mira arriba":
        startAngle = -pi / 2 - sweep / 2;
        break;
      case "Mira abajo":
        startAngle = pi / 2 - sweep / 2;
        break;
      case "Mira a la izquierda":
        startAngle = pi - sweep / 2;
        break;
      case "Mira a la derecha":
        startAngle = 0 - sweep / 2;
        break;
      case "Mira izquierda arriba":
        startAngle = -3 * pi / 4 - sweep / 2;
        break;
      case "Mira derecha arriba":
        startAngle = -pi / 4 - sweep / 2;
        break;
      case "Mira izquierda abajo":
        startAngle = 3 * pi / 4 - sweep / 2;
        break;
      case "Mira derecha abajo":
        startAngle = pi / 4 - sweep / 2;
        break;
      default: return;
    }

    // Dibujar arco completo de la sección
    final steps = 40; // más pasos = arco más suave
    final path = Path();

    for (int i = 0; i <= steps; i++) {
      double theta = startAngle + (sweep / steps) * i;
      double x = cx + radius * cos(theta);
      double y = cy + radius * sin(theta);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(path, activePaint);
  }


  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class OvalGuideDebugPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final rx = size.width / 2;
    final ry = size.height / 2;

    final basePaint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    // Dibuja el óvalo
    canvas.drawOval(Rect.fromLTWH(0, 0, size.width, size.height), basePaint);

    final linePaint = Paint()
      ..color = Colors.red
      ..strokeWidth = 2;

    // Dividir en 6 partes: 0°, 60°, 120°, 180°, 240°, 300°
    for (int i = 0; i < 6; i++) {
      double theta = i * pi / 3; // 0, 60, 120, ...
      double x = cx + rx * cos(theta);
      double y = cy + ry * sin(theta);

      canvas.drawLine(Offset(cx, cy), Offset(x, y), linePaint);
    }

    // Línea adicional de arriba a abajo (eje vertical)
    canvas.drawLine(
      Offset(cx, cy - ry), // arriba
      Offset(cx, cy + ry), // abajo
      linePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}




class LivenessTest extends StatefulWidget {
  final CameraDescription camera;
  const LivenessTest({super.key, required this.camera});

  @override
  State<LivenessTest> createState() => _LivenessTestState();
}

class _LivenessTestState extends State<LivenessTest> {
  late CameraController _controller;
  late FaceDetector _faceDetector;
  bool _isDetecting = false;
  String currentAction = "";
  int successPercent = 0;
  DateTime lastSuccessTime = DateTime.now();
  late Future<void> _initializeControllerFuture;
  bool isFaceAligned = false; // ✅ Nuevo estado
  bool errorDistancia = false; // ✅ Nuevo estado
  final double minFaceHeight = 80; // altura mínima de la cara para estar suficientemente cerca
  final double maxFaceHeight = 180; // altura máxima de la cara para no estar muy cerca
  String faceMessage = "Encuadra tu rostro en el óvalo"; // Nuevo estado para el mensaje
  bool start = false;
  bool start2 = false;
  // Declaraciones fuera de la función (estado de la clase)
  Timer? countdownTimer;
  int countdown = 5;
  bool isCountingDown = false;
  XFile? capturedPhoto;
  bool photoError = false;



  final List<String> actions = [
    "Mira a la derecha",
    "Mira a la izquierda",
    "Mira arriba",
    "Mira abajo",
    "Mira izquierda arriba",
    "Mira derecha arriba",
    "Mira izquierda abajo",
    "Mira derecha abajo",
    "Parpadea",
    "Sonríe"
  ];


  @override
void initState() {
  super.initState();
  _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      enableTracking: true,
      enableContours: true,
    ),
  );

  // ✅ Asignamos correctamente el Future
  _initializeControllerFuture = _initializeCamera();
}

  Future<void> _initializeCamera() async {
    _controller = CameraController(
      widget.camera,
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await _controller.initialize();
    _controller.startImageStream(_processCameraImage);
  }

  void _selectRandomAction() {
    final currentActionIndex = Random().nextInt(actions.length); // guardamos el índice
    currentAction = actions[currentActionIndex];
    faceMessage = currentActionIndex >= 8 ? currentAction : '';
    setState(() {});
  }

  Future<void> _takePhoto() async {
    try {
      if (!_controller.value.isInitialized || _controller.value.isTakingPicture) {
        return;
      }

      // Tomar la foto
      final XFile file = await _controller.takePicture();
      capturedPhoto = file; // guardamos la foto en el estado
    bool eyesOpen = await validateEyesOpen(File(file.path));
        if (!eyesOpen) {
      faceMessage = "Abre los ojos y vuelve a intentarlo";
      // reiniciar todo
      photoError = true;
      setState(() {});

      _controller.stopImageStream();

      return;
    }

      // Puedes guardar la ruta o mostrarla
      print('Foto tomada en: ${file.path}');



    } catch (e) {
      debugPrint('Error al tomar la foto: $e');
    }
  }

  Future<bool> validateEyesOpen(File photoFile) async {
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        enableClassification: true, // NECESARIO para detectar ojos abiertos
        minFaceSize: 0.2,
      ),
    );

    final inputImage = InputImage.fromFile(photoFile);
    final faces = await detector.processImage(inputImage);

    if (faces.isEmpty) {
      print("No se detectó ningún rostro");
      return false;
    }

    final face = faces.first;

    double leftProb = face.leftEyeOpenProbability ?? 0.0;
    double rightProb = face.rightEyeOpenProbability ?? 0.0;

    print("🟦 Ojo izquierdo: $leftProb");
    print("🟦 Ojo derecho: $rightProb");

    detector.close();

    // Consideramos ojos abiertos si ambos > 0.55
    return leftProb > 0.55 && rightProb > 0.55;
  }

  Future<void> _processCameraImage(CameraImage image) async {
  if (_isDetecting) return;
  _isDetecting = true;

  try {
    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    final rotation = InputImageRotationValue.fromRawValue(widget.camera.sensorOrientation)
        ?? InputImageRotation.rotation0deg;
    final format = InputImageFormatValue.fromRawValue(image.format.raw)
        ?? InputImageFormat.yuv_420_888;
  

    // ✅ Crear InputImage seguro
    final inputImage = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes[0].bytesPerRow,
      ),
    );



    final faces = await _faceDetector.processImage(inputImage);

    num gracePeriod = 30; // margen


    // Dentro de _processCameraImage
    if (faces.isNotEmpty) {
        final face = faces.first;
        final faceBox = face.boundingBox;
        final faceHeight = faceBox.height;

      // Validación de alineación
      if (faceHeight < minFaceHeight) {
        errorDistancia = true;
        faceMessage = "Acerca tu rostro";

      } else if (faceHeight > maxFaceHeight) {
        errorDistancia = true;
        faceMessage = "Aléjate un poco";
      } else {
        if(errorDistancia){
          faceMessage = "";
          errorDistancia = false;

        }

        if (!isCountingDown && !isFaceAligned && !photoError && capturedPhoto == null) {
          // El rostro está alineado y aún no se inició la cuenta regresiva
          
          faceMessage = 'Quédate quieto';
          isCountingDown = true;
          countdown = 6;

          countdownTimer = Timer.periodic(Duration(seconds: 1), (timer) async {
            if (countdown > 1 && !photoError && capturedPhoto == null) {
              countdown--;
              setState(() {
                faceMessage = countdown.toString(); // mostramos la cuenta regresiva
              });
            } else if(!photoError && capturedPhoto == null){
              timer.cancel();
              isCountingDown = false;

              // ✅ Verificar ojos abiertos antes de tomar la foto
              final face = faces.isNotEmpty ? faces.first : null;
              if (face != null &&
                  face.leftEyeOpenProbability != null &&
                  face.rightEyeOpenProbability != null &&
                  face.leftEyeOpenProbability! > 0.8 &&
                  face.rightEyeOpenProbability! > 0.8) {
                // Ojos abiertos: tomar la foto
                isFaceAligned = true;
                start = true;
                setState(() {});
                _takePhoto();
                _selectRandomAction();
              } else {
                _takePhoto();
                setState(() {});
              }
            }
          });
        }
      }
      setState(() {});
        if(isFaceAligned && !isCountingDown && !errorDistancia){
          bool passed = false;
          // Invertir ejes para cámara frontal
          double headY = -(face.headEulerAngleY ?? 0); // horizontal
          double headX = -(face.headEulerAngleX ?? 0); // vertical

          // Validación de acción (mirar izquierda/derecha, parpadear, sonreír)
          switch (currentAction) {
            case "Mira a la derecha":
              if (headY > 15){
                passed = true;
                 start2 = true;
              } 
              break;
            case "Mira a la izquierda":
              if (headY < -15){
                 passed = true;
                  start2 = true;
              }
              break;
            case "Mira arriba":
              if (headX < -10) {
                passed = true; 
                start2 = true;
              }
              break;
            case "Mira abajo":
              if (headX > 10) {
                passed = true; 
                start2 = true;
              }
              break;
            case "Mira izquierda arriba":
              if (headY < -15 && headX < -10) {
                passed = true;
                 start2 = true;
              }
              break;
            case "Mira derecha arriba":
              if (headY > 15 && headX < -10){
                 passed = true; 
                 start2 = true;
              }
              break;
            case "Mira izquierda abajo":
              if (headY < -15 && headX > 10){
                 passed = true; 
                 start2 = true;
              }
              break;
            case "Mira derecha abajo":
              if (headY > 15 && headX > 10) {
                passed = true; 
                start2 = true;
              }
              break;
            case "Parpadea":
              if (face.leftEyeOpenProbability != null &&
                  face.rightEyeOpenProbability != null &&
                  face.leftEyeOpenProbability! < 0.5 &&
                  face.rightEyeOpenProbability! < 0.5) {
                start2 = true;
                passed = true;
              }
              break;
            case "Sonríe":
              if (face.smilingProbability != null &&
                  face.smilingProbability! > 0.7) {
                start2 = true;
                passed = true;
              }
              break;
          }


          if (passed) {
            // Acción cumplida, sumamos progreso
            successPercent += 15;
            lastSuccessTime = DateTime.now(); // reinicia contador
              // Vibrar el móvil
            if (await Vibration.hasVibrator()) {
              Vibration.vibrate(duration: 200); // duración en ms
            }

            if (successPercent >= 100) {
              faceMessage = 'Foto tomada';
              _controller.stopImageStream();
              setState(() {});

            } else {
              _selectRandomAction();
            }
          } else {
            final a = DateTime.now().difference(lastSuccessTime);
            if (a.inSeconds > 5 &&  start2) {
              successPercent -= 5;
              lastSuccessTime = DateTime.now();
              if(successPercent <=0){
                isFaceAligned = false;
                start2 = false;
                start = false;
                currentAction = '';
                capturedPhoto == null;

                countdownTimer?.cancel();
                successPercent = 0;
                faceMessage = "Encuadra tu rostro en el circulo";
                setState(() {});
              }

            }
          }
        }
        setState(() {});

    }else{
      final a = DateTime.now().difference(lastSuccessTime);
      if (a.inSeconds > gracePeriod || !start) {
        isFaceAligned = false;
        isCountingDown = false;
                start2 = false;
                start = false;
  currentAction = '';

        countdownTimer?.cancel();
        successPercent = 0;
        faceMessage = "Encuadra tu rostro en el circulo";
        setState(() {});
      }

}

  } catch (e) {
    debugPrint("Error procesando imagen: $e");
  }

  _isDetecting = false;
}


  @override
  void dispose() {
    _controller.dispose();
    _faceDetector.close();
    super.dispose();
  }

bool isFaceUltraStrictlyCovered(Face face) {
  // 1️⃣ Contornos clave
  final requiredContours = [
    FaceContourType.leftEye,
    FaceContourType.rightEye,
    FaceContourType.upperLipTop,
    FaceContourType.lowerLipBottom,
    FaceContourType.noseBridge
  ];

  for (var type in requiredContours) {
    final points = face.contours[type]?.points;
    if (points == null || points.isEmpty) {
      return true; // cualquier contorno faltante → cubierto
    }
  }

  // 2️⃣ Ojos cerrados o cubiertos (ultra estricto)
  if (face.leftEyeOpenProbability != null && face.rightEyeOpenProbability != null) {
    if (face.leftEyeOpenProbability! < 0.95 || face.rightEyeOpenProbability! < 0.95) {
      return true;
    }
  }

  // 3️⃣ Boca cubierta: medir altura y anchura usando puntos de labios
  final upperLipTop = face.contours[FaceContourType.upperLipTop]?.points;
  final lowerLipBottom = face.contours[FaceContourType.lowerLipBottom]?.points;
  final upperLipBottom = face.contours[FaceContourType.upperLipBottom]?.points;
  final lowerLipTop = face.contours[FaceContourType.lowerLipTop]?.points;

  final allMouthPoints = [
    ...?upperLipTop,
    ...?upperLipBottom,
    ...?lowerLipTop,
    ...?lowerLipBottom
  ];

  if (allMouthPoints.isEmpty) return true;

  final minY = allMouthPoints.map((p) => p.y).reduce((a, b) => a < b ? a : b);
  final maxY = allMouthPoints.map((p) => p.y).reduce((a, b) => a > b ? a : b);
  final minX = allMouthPoints.map((p) => p.x).reduce((a, b) => a < b ? a : b);
  final maxX = allMouthPoints.map((p) => p.x).reduce((a, b) => a > b ? a : b);

  final mouthHeight = maxY - minY;
  final mouthWidth = maxX - minX;

  if (mouthHeight < 6 || mouthWidth < 20) return true; // boca cubierta o muy cerrada

  // 4️⃣ Nariz parcialmente cubierta
  final noseBridge = face.contours[FaceContourType.noseBridge]?.points;
  if (noseBridge != null && noseBridge.isNotEmpty) {
    final noseLength = noseBridge.last.y - noseBridge.first.y;
    if (noseLength < 20) return true; // posible que la nariz esté cubierta
  }

  // 5️⃣ Tamaño y proporción del rostro
  final bbox = face.boundingBox;
  final faceHeight = bbox.height;
  final faceWidth = bbox.width;
  if (faceHeight < 80 || faceWidth < 60 || (faceWidth / faceHeight) < 0.4) return true;

  // 6️⃣ Verificar simetría de ojos (posible obstrucción lateral)
  final leftEyePoints = face.contours[FaceContourType.leftEye]?.points;
  final rightEyePoints = face.contours[FaceContourType.rightEye]?.points;
  if (leftEyePoints != null &&
      rightEyePoints != null &&
      leftEyePoints.isNotEmpty &&
      rightEyePoints.isNotEmpty) {
    final leftY = leftEyePoints.map((p) => p.y).reduce((a, b) => a < b ? a : b);
    final rightY = rightEyePoints.map((p) => p.y).reduce((a, b) => a < b ? a : b);
    if ((leftY - rightY).abs() > 15) return true; // ojo cubierto o inclinación extrema
  }

  // Si pasa todo, el rostro NO está cubierto
  return false;
}

  Future<void> _resetLivenessTest() async {
  if (!_controller.value.isStreamingImages) {
    photoError = false;

    await _controller.startImageStream(_processCameraImage);
  }

  // Limpiar foto tomada
  capturedPhoto = null;

  // Reiniciar estados
  isFaceAligned = false;
  start = false;
  successPercent = 0;
  faceMessage = "Encuadra tu rostro en el óvalo";
  lastSuccessTime = DateTime.now();
  currentAction = '';

  // Refrescar UI
  setState(() {});
}

@override
Widget build(BuildContext context) {
  return Scaffold(
    backgroundColor: Colors.white, // fondo blanco
    body: FutureBuilder(
      future: _initializeControllerFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          return Stack(
            alignment: Alignment.topCenter,
            children: [
              // Barra de progreso arriba
              Positioned(
                top: 40,
                left: 30,
                right: 30,
                child: LinearProgressIndicator(
                  value: successPercent / 100,
                  backgroundColor: Colors.grey[300],
                  color: Colors.green,
                  minHeight: 10,
                ),
              ),

              // Cámara oval con guía y fragmento verde
              Positioned(
                top: 120, // mover oval más arriba
                child: ClipOval(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Cámara
                      SizedBox(
                        width: 250,
                        height: 250,
                        child: ClipOval(
                          child: FittedBox(
                            fit: BoxFit.cover, // <- llena el círculo sin aplastar
                            child: SizedBox(
                              width: _controller.value.previewSize!.height,
                              height: _controller.value.previewSize!.width,
                              child: CameraPreview(_controller),
                            ),
                          ),
                        ),
                      ),



                      // Fragmento verde dinámico
                        SizedBox(
                          width: 250,
                          height: 250,
                          child: CustomPaint(
                            painter: OvalGuidePainter(currentAction: currentAction),
                          ),
                        ),
                    ],
                  ),
                ),
              ),


              if ((capturedPhoto != null && successPercent >=100) || (capturedPhoto != null && photoError))
                Positioned(
                  top: 120,
                  child: ClipOval(
                    child: SizedBox(
                      width: 250,
                      height: 250,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()..scale(-1.0, 1.0), // voltea horizontal
                        child: Image.file(
                          File(capturedPhoto!.path),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                ),

                Positioned(
                  bottom: 30,
                  right: 30,
                  child: ElevatedButton(
                    onPressed: _resetLivenessTest,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                    child: const Text(
                      'Reiniciar',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),

              if(faceMessage.isNotEmpty)
              Positioned(
                top: 240,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    faceMessage,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

            ],
          );
        } else {
          return const Center(child: CircularProgressIndicator());
        }
      },
    ),
  );
}


}
