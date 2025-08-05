import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:vibration/vibration.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

const int serverPort = 34567;

@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(MyTaskHandler());
}

class MyTaskHandler implements TaskHandler {
  ServerSocket? _socket;
  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  final AudioPlayer _player = AudioPlayer();
  int _notifId = 0;

  @override
  Future<void> onStart(DateTime timestamp, SendPort? sendPort) async {
    print('MyTaskHandler: onStart ejecutado.'); // DEBUG
    await _notifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await _runServer(sendPort);
  }

  @override
  void onRepeatEvent(DateTime timestamp, SendPort? sendPort) {
    // Ejemplo: podrías enviar heartbeat si quieres
  }

  @override
  Future<void> onDestroy(DateTime timestamp, SendPort? sendPort) async {
    print('MyTaskHandler: onDestroy ejecutado.'); // DEBUG
    await _player.dispose();
    await _socket?.close();
  }

  @override
  void onNotificationButtonPressed(String id) {}
  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp('/');
  @override
  void onNotificationDismissed() {}
  @override
  void onReceiveData(Object data) {
    // Si quisieras comunicar UI → servicio
  }

  Future<void> _runServer(SendPort? sendPort) async {
    print('MyTaskHandler: _runServer iniciado.'); // DEBUG
    final ip = await NetworkInfo().getWifiIP();
    print('MyTaskHandler: IP obtenida: $ip'); // DEBUG
    if (ip == null) {
      FlutterForegroundTask.updateService(
        notificationTitle: 'Servidor TCP',
        notificationText: 'No hay IP Wi‑Fi',
      );
      // Envía el estado de "OFF" a la UI
      sendPort?.send({'status': 'OFF', 'message': 'No hay IP Wi-Fi'});
      print('MyTaskHandler: Enviado estado OFF (No hay IP).'); // DEBUG
      return;
    }

    try {
      _socket = await ServerSocket.bind(InternetAddress.anyIPv4, serverPort);
      print('MyTaskHandler: Servidor enlazado a $ip:$serverPort'); // DEBUG
      FlutterForegroundTask.updateService(
        notificationTitle: 'Servidor activo',
        notificationText: 'Escuchando en $ip:$serverPort',
      );
      // Envía el estado de "ON" y la IP a la UI
      sendPort?.send({'status': 'ON', 'ip': ip, 'port': serverPort});
      print('MyTaskHandler: Enviado estado ON.'); // DEBUG

      _socket!.listen((client) {
        print('MyTaskHandler: Cliente conectado desde ${client.remoteAddress.address}'); // DEBUG
        client.listen((data) async {
          final msg = utf8.decode(data).trim();
          if (msg.isNotEmpty) {
            print('MyTaskHandler: Mensaje recibido: $msg'); // DEBUG
            _sendHighPriorityNotification(msg);
            if (await Vibration.hasVibrator() ?? false) Vibration.vibrate(duration: 500);
            try {
              await _player.setAsset('assets/sound.mp3');
              await _player.play();
            } catch (e) { // Changed _ to e
              print('MyTaskHandler: Error al reproducir sonido: $e'); // DEBUG
            }
            sendPort?.send({'message': msg});
          }
        });
      });
    } catch (e) {
      // Manejo de errores si el servidor no puede iniciarse
      print('MyTaskHandler: Error al iniciar el servidor: $e'); // DEBUG
      FlutterForegroundTask.updateService(
        notificationTitle: 'Servidor TCP',
        notificationText: 'Error al iniciar el servidor: $e',
      );
      // Envía el estado de "OFF" a la UI debido a un error
      sendPort?.send({'status': 'OFF', 'message': 'Error al iniciar el servidor: $e'});
      print('MyTaskHandler: Enviado estado OFF (Error).'); // DEBUG
    }
  }

  Future<void> _sendHighPriorityNotification(String body) async {
    const android = AndroidNotificationDetails(
      'urgent_channel',
      'Mensajes Urgentes',
      channelDescription: 'Notificaciones con prioridad alta',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      fullScreenIntent: true,
    );
    await _notifications.show(_notifId++, 'Nuevo mensaje', body, const NotificationDetails(android: android));
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Permission.notification.request();

  // Solicitar permiso para ignorar optimizaciones de batería
  if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
    await FlutterForegroundTask.requestIgnoreBatteryOptimization();
  }

  // Solicitar permiso SYSTEM_ALERT_WINDOW si es necesario para launchApp
  if (Platform.isAndroid) {
    if (!await FlutterForegroundTask.canDrawOverlays) {
      await FlutterForegroundTask.openSystemAlertWindowSettings();
    }
  }

  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'tcp_channel',
      channelName: 'Servicio TCP',
      channelDescription: 'Servidor TCP en segundo plano',
      iconData: const NotificationIconData(
        resType: ResourceType.mipmap,
        resPrefix: ResourcePrefix.ic,
        name: 'launcher',
      ),
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: const ForegroundTaskOptions(
      interval: 5000,
      autoRunOnBoot: false,
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );

  await FlutterForegroundTask.startService(
    notificationTitle: 'Servidor TCP Flutter',
    notificationText: 'Inicializando servicio...',
    callback: startCallback,
  );

  runApp(const ServerApp());
}

class ServerApp extends StatelessWidget {
  const ServerApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(home: HomePage());
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _ip = 'Buscando IP…';
  String _serverStatus = 'Inicializando...'; // Nuevo estado para el servidor
  final List<String> _messages = [];
  StreamSubscription? _receivePortSubscription;

  @override
  void initState() {
    super.initState();
    _loadIp(); // Carga la IP inicial
    _initReceivePort(); // Inicializa el puerto de comunicación
  }

  void _initReceivePort() {
    _receivePortSubscription = FlutterForegroundTask.receivePort?.listen((data) {
      print('HomePage: Datos recibidos del servicio: $data'); // DEBUG
      _onReceiveData(data);
    });
  }

  @override
  void dispose() {
    _receivePortSubscription?.cancel();
    super.dispose();
  }

  void _onReceiveData(Object data) {
    if (data is Map<String, dynamic>) {
      if (data['message'] != null) {
        setState(() {
          _messages.add(data['message'] as String);
        });
      }
      // Actualiza el estado del servidor si se recibe
      if (data['status'] != null) {
        setState(() {
          _serverStatus = data['status'] as String;
          if (_serverStatus == 'ON' && data['ip'] != null && data['port'] != null) {
            _ip = '${data['ip']}:${data['port']}';
          } else if (_serverStatus == 'OFF' && data['message'] != null) {
            _ip = data['message'] as String; // Muestra el mensaje de error o "No hay IP"
          }
        });
      }
    }
  }

  Future<void> _loadIp() async {
    final ip = await NetworkInfo().getWifiIP();
    setState(() {
      _ip = ip ?? 'No disponible';
      // Si la IP se carga aquí, y no hay un mensaje de estado del servicio,
      // asumimos que el servicio aún no ha reportado su estado final.
      if (ip != null) {
        _serverStatus = 'Esperando conexión del servicio...';
      } else {
        _serverStatus = 'Servidor OFF';
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Servidor TCP Flutter')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // Muestra el estado del servidor
              Text('Estado del Servidor: $_serverStatus',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: _serverStatus == 'ON' ? Colors.green : Colors.red,
                  )),
              const SizedBox(height: 8), // Espacio entre los textos
              // Muestra la dirección IP y el puerto
              Text('Escuchando en: $_ip', style: const TextStyle(fontSize: 16)),
              const Divider(),
              Expanded(
                child: _messages.isEmpty
                    ? const Center(child: Text('Esperando mensajes...'))
                    : ListView.builder(
                        itemCount: _messages.length,
                        itemBuilder: (_, index) => ListTile(
                          leading: const Icon(Icons.message),
                          title: Text(_messages[index]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      );
}
