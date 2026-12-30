import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:external_app_launcher/external_app_launcher.dart';
import 'package:torch_light/torch_light.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

void main() => runApp(const NedApp());

class NedApp extends StatelessWidget {
  const NedApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const NedMainScreen(),
    );
  }
}

class ChatMsg {
  final String sender, text;
  final String? mediaType, mediaUrl, localAttachment;
  ChatMsg({
    required this.sender,
    required this.text,
    this.mediaType,
    this.mediaUrl,
    this.localAttachment,
  });
}

class NedMainScreen extends StatefulWidget {
  const NedMainScreen({super.key});
  @override
  State<NedMainScreen> createState() => _NedMainScreenState();
}

class _NedMainScreenState extends State<NedMainScreen>
    with SingleTickerProviderStateMixin {
  String _hostUrl = "https://" + "ned-server" + ".onrender.com";
  late AnimationController _rot;
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatMsg> _msgs = [];
  bool _listening = false, _hudMode = true, _busy = false, _muted = false;
  int _themeIdx =
      2; // 0: Black, 1: Orange, 2: Blue (J.A.R.V.I.S. default), 3: Light Purple
  String _dev = (!kIsWeb && Platform.isWindows) ? "LAPTOP" : "ANDROID";
  PlatformFile? _pickedFile;

  @override
  void initState() {
    super.initState();
    _rot = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _rot.dispose();
    super.dispose();
  }

  Color get _accent => [
    const Color(0xFFE2E8F0), // Black (Stealth Silver)
    const Color(0xFFFF8C24), // Orange (Solar Amber)
    const Color(0xFF38BDF8), // Blue (J.A.R.V.I.S. Cyan)
    const Color(0xFFC5C0E0), // Light Purple (Lavender)
  ][_themeIdx];

  List<Color> get _bgGrad => [
    [const Color(0xFF050505), const Color(0xFF141414)],
    [const Color(0xFF0D0702), const Color(0xFF241104)],
    [const Color(0xFF020A14), const Color(0xFF061E38)],
    [const Color(0xFF090812), const Color(0xFF1A1633)],
  ][_themeIdx];

  Future<void> _pickAttachment() async {
    final res = await FilePicker.pickFiles(type: FileType.any);
    if (res.isNotEmpty) {
      setState(() => _pickedFile = res.first);
    }
  }

  Future<void> _downloadAndOpen(String relUrl) async {
    final res = await http.get(Uri.parse("$_hostUrl$relUrl"));
    final dir = await getTemporaryDirectory();
    final file = File("${dir.path}/${relUrl.split('/').last}");
    await file.writeAsBytes(res.bodyBytes);
    await OpenFilex.open(file.path);
  }

  void _scrollDown() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send(String t) async {
    final q = t.trim();
    final att = _pickedFile;
    if (q.isEmpty && att == null) return;
    _ctrl.clear();
    setState(() {
      _pickedFile = null;
      _busy = true;
      _msgs.add(
        ChatMsg(
          sender: "YOU",
          text: q.isEmpty ? "Sent ${att!.name}" : q,
          localAttachment: att?.name,
        ),
      );
    });
    _scrollDown();

    try {
      final req = http.MultipartRequest("POST", Uri.parse("$_hostUrl/command"));
      req.fields["text"] = "[$_dev] $q";
      if (att != null && att.path != null) {
        req.files.add(await http.MultipartFile.fromPath("file", att.path!));
      }
      final streamed = await req.send();
      final body = await streamed.stream.bytesToString();
      String reply = jsonDecode(body)["reply"] ?? "No reply.";

      String? mType, mUrl;
      final mm = RegExp(r'\[MEDIA_FILE:(.*?):(.*?)\]').firstMatch(reply);
      if (mm != null) {
        mType = mm.group(1)!.trim();
        mUrl = mm.group(2)!.trim();
        reply = reply.replaceAll(mm.group(0)!, "").trim();
      }

      final pm = RegExp(r'\[PHONE_CMD:(.*?):(.*?)\]').firstMatch(reply);
      if (pm != null) {
        final type = pm.group(1)!.trim();
        final target = pm.group(2)!.trim().toLowerCase();
        reply = reply.replaceAll(pm.group(0)!, "").trim();
        if (type == "torch") {
          target == "on"
              ? await TorchLight.enableTorch()
              : await TorchLight.disableTorch();
        } else if (type == "search_youtube") {
          await launchUrl(
            Uri.parse("https://youtube.com{Uri.encodeComponent(target)}"),
            mode: LaunchMode.externalApplication,
          );
        } else if (type == "search_google") {
          await launchUrl(
            Uri.parse("https://google.com{Uri.encodeComponent(target)}"),
            mode: LaunchMode.externalApplication,
          );
        } else if (type == "open_app") {
          final pkgs = {
            "calculator": "com.google.android.calculator",
            "youtube": "com.google.android.youtube",
            "whatsapp": "com.whatsapp",
            "camera": "com.android.camera",
            "chrome": "com.android.chrome",
            "maps": "com.google.android.apps.maps",
            "spotify": "com.spotify.music",
            "instagram": "com.instagram.android",
          };
          final pkg = pkgs[target];
          if (pkg != null)
            await LaunchApp.openApp(androidPackageName: pkg, openStore: false);
        }
      }

      setState(() {
        _busy = false;
        _msgs.add(
          ChatMsg(
            sender: "N.E.D.",
            text: reply.isEmpty ? "Done!" : reply,
            mediaType: mType,
            mediaUrl: mUrl,
          ),
        );
      });
      _scrollDown();
      if (!_muted && reply.isNotEmpty) await _tts.speak(reply);
    } catch (_) {
      setState(() {
        _busy = false;
        _msgs.add(
          ChatMsg(sender: "N.E.D.", text: "Cannot reach server at $_hostUrl"),
        );
      });
      _scrollDown();
    }
  }

  Future<void> _listen() async {
    if (!_listening && await _speech.initialize()) {
      setState(() => _listening = true);
      _speech.listen(
        onResult: (r) {
          if (r.finalResult) {
            setState(() => _listening = false);
            _send(r.recognizedWords);
          }
        },
      );
    } else {
      _speech.stop();
      setState(() => _listening = false);
    }
  }

  void _editUrl() {
    final c = TextEditingController(text: _hostUrl);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Server URL"),
        content: TextField(controller: c),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => _hostUrl = c.text.trim());
              Navigator.pop(context);
            },
            child: const Text("SAVE"),
          ),
        ],
      ),
    );
  }

  Widget _glass(Widget child, {EdgeInsets? pad, double rad = 18}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(rad),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: pad ?? const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rad),
            color: _accent.withOpacity(0.09),
            border: Border.all(color: _accent.withOpacity(0.45), width: 1.2),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _gyroCore(double sz) {
    final col = _listening ? Colors.redAccent : _accent;
    return GestureDetector(
      onTap: _listen,
      child: SizedBox(
        width: sz,
        height: sz,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: _rot,
              builder: (_, __) => CustomPaint(
                size: Size(sz, sz),
                painter: _Gyro3DPainter(col, _rot.value),
              ),
            ),
            Container(
              width: sz * 0.28,
              height: sz * 0.28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [Colors.white, col, col.withOpacity(0.1)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: col.withOpacity(0.85),
                    blurRadius: 36,
                    spreadRadius: 6,
                  ),
                ],
              ),
              child: Icon(
                _listening ? Icons.graphic_eq : Icons.mic_rounded,
                color: Colors.black87,
                size: sz * 0.12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hudCard(ChatMsg m, {required bool isNed}) {
    return Align(
      alignment: isNed ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 290),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: isNed
              ? _accent.withOpacity(0.14)
              : Colors.white.withOpacity(0.08),
          border: Border(
            left: isNed
                ? BorderSide(color: _accent, width: 3)
                : BorderSide(color: _accent.withOpacity(0.3)),
            right: !isNed
                ? BorderSide(color: _accent, width: 3)
                : BorderSide(color: _accent.withOpacity(0.3)),
            top: BorderSide(color: _accent.withOpacity(0.35)),
            bottom: BorderSide(color: _accent.withOpacity(0.35)),
          ),
        ),
        child: Column(
          crossAxisAlignment: isNed
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [
            Text(
              isNed ? "N.E.D. // CORE" : "USER // CMD",
              style: TextStyle(
                color: _accent,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 4),
            if (m.localAttachment != null)
              Text(
                "📎 ${m.localAttachment}",
                style: TextStyle(color: _accent, fontSize: 11),
              ),
            if (m.text.isNotEmpty)
              Text(m.text, style: const TextStyle(fontSize: 13)),
            if (m.mediaType == "image" && m.mediaUrl != null) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  "$_hostUrl${m.mediaUrl}",
                  height: 150,
                  fit: BoxFit.cover,
                ),
              ),
            ],
            if (m.mediaUrl != null)
              TextButton.icon(
                onPressed: () => _downloadAndOpen(m.mediaUrl!),
                icon: Icon(Icons.download_rounded, color: _accent, size: 15),
                label: Text(
                  "OPEN ${m.mediaType?.toUpperCase() ?? 'FILE'}",
                  style: TextStyle(color: _accent, fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _senderBar() {
    return _glass(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_pickedFile != null)
            Row(
              children: [
                Icon(Icons.attach_file, color: _accent, size: 15),
                Expanded(
                  child: Text(
                    _pickedFile!.name,
                    style: TextStyle(color: _accent, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _pickedFile = null),
                  icon: const Icon(Icons.close, size: 15),
                ),
              ],
            ),
          Row(
            children: [
              IconButton(
                onPressed: _pickAttachment,
                icon: Icon(Icons.attach_file_rounded, color: _accent),
              ),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  onSubmitted: _send,
                  decoration: const InputDecoration(
                    hintText: "Transmit command to N.E.D...",
                    border: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                onPressed: _listen,
                icon: Icon(
                  _listening ? Icons.stop_circle : Icons.mic_rounded,
                  color: _accent,
                ),
              ),
              IconButton(
                onPressed: () => _send(_ctrl.text),
                icon: Icon(Icons.send_rounded, color: _accent),
              ),
            ],
          ),
        ],
      ),
      pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      rad: 24,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = [
      const Color(0xFFE2E8F0),
      const Color(0xFFFF8C24),
      const Color(0xFF38BDF8),
      const Color(0xFFC5C0E0),
    ];
    final nedMsgs = _msgs.where((m) => m.sender == "N.E.D.").toList();
    final myMsgs = _msgs.where((m) => m.sender == "YOU").toList();

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: _bgGrad,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _glass(
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      InkWell(
                        onTap: () => setState(() => _hudMode = !_hudMode),
                        child: Text(
                          _hudMode ? "GYRO HUD" : "SPLIT FEED",
                          style: TextStyle(
                            color: _accent,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.5,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Row(
                        children: List.generate(
                          4,
                          (i) => GestureDetector(
                            onTap: () => setState(() => _themeIdx = i),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == 0 ? Colors.black : palette[i],
                                border: Border.all(
                                  color: _themeIdx == i
                                      ? Colors.white
                                      : Colors.white30,
                                  width: _themeIdx == i ? 2 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          InkWell(
                            onTap: () => setState(() => _muted = !_muted),
                            child: Icon(
                              _muted
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              color: _accent,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: _editUrl,
                            child: Icon(
                              Icons.link_rounded,
                              color: _accent,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final wide = box.maxWidth > 720;
                      if (wide) {
                        return Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: ListView.builder(
                                itemCount: nedMsgs.length,
                                itemBuilder: (_, i) =>
                                    _hudCard(nedMsgs[i], isNed: true),
                              ),
                            ),
                            Expanded(
                              flex: 4,
                              child: Center(
                                child: _gyroCore(
                                  min(box.maxHeight * 0.78, 340),
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: ListView.builder(
                                itemCount: myMsgs.length,
                                itemBuilder: (_, i) =>
                                    _hudCard(myMsgs[i], isNed: false),
                              ),
                            ),
                          ],
                        );
                      }
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Opacity(
                            opacity: _msgs.isEmpty ? 1.0 : 0.35,
                            child: _gyroCore(230),
                          ),
                          ListView.builder(
                            controller: _scroll,
                            itemCount: _msgs.length,
                            itemBuilder: (_, i) => _hudCard(
                              _msgs[i],
                              isNed: _msgs[i].sender == "N.E.D.",
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_busy)
                  LinearProgressIndicator(
                    color: _accent,
                    backgroundColor: Colors.transparent,
                  ),
                const SizedBox(height: 8),
                _senderBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Gyro3DPainter extends CustomPainter {
  final Color c;
  final double t;
  _Gyro3DPainter(this.c, this.t);

  void _drawRing(
    Canvas canvas,
    Offset ctr,
    double rx,
    double ry,
    double tilt,
    double stroke,
    bool ticks,
  ) {
    canvas.save();
    canvas.translate(ctr.dx, ctr.dy);
    canvas.rotate(tilt);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: rx * 2,
      height: ry * 2,
    );
    final p = Paint()
      ..color = c.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final glow = Paint()
      ..color = c.withOpacity(0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke + 4
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawOval(rect, glow);
    canvas.drawOval(rect, p);
    if (ticks) {
      final tp = Paint()
        ..color = c.withOpacity(0.65)
        ..strokeWidth = 1.4;
      for (int i = 0; i < 36; i++) {
        final a = i * (2 * pi / 36) + t * 2 * pi;
        canvas.drawLine(
          Offset((rx - 6) * cos(a), (ry - 6) * sin(a)),
          Offset(rx * cos(a), ry * sin(a)),
          tp,
        );
      }
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final ctr = Offset(s.width / 2, s.height / 2);
    final r = s.width * 0.46;
    final a = t * 2 * pi;
    _drawRing(canvas, ctr, r, r, 0, 3.2, true);
    _drawRing(canvas, ctr, r * 0.90, r * 0.36, a, 3.6, false);
    _drawRing(canvas, ctr, r * 0.82, r * 0.32, -a * 1.3 + 1.0, 3.0, true);
    _drawRing(canvas, ctr, r * 0.70, r * 0.28, a * 0.8 + 2.1, 2.4, false);
    _drawRing(canvas, ctr, r * 0.56, r * 0.56, -a, 2.0, true);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
