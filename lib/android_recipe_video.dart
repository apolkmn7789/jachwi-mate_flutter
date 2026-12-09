import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// On Android the direct YouTube embed identifies its host app via Referer.
class AndroidRecipeVideo extends StatefulWidget {
  const AndroidRecipeVideo({super.key, required this.videoId});

  final String videoId;

  @override
  State<AndroidRecipeVideo> createState() => _AndroidRecipeVideoState();
}

class _AndroidRecipeVideoState extends State<AndroidRecipeVideo> {
  late final Future<WebViewController> player = load();

  Future<WebViewController> load() async {
    const channel = MethodChannel('jachwimate/app');
    final appId = await channel.invokeMethod<String>('applicationId');
    if (appId == null || appId.isEmpty) {
      throw StateError('Android application ID unavailable');
    }
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.loadRequest(
      Uri.https('www.youtube.com', '/embed/${widget.videoId}', {
        'playsinline': '1',
        'fs': '0',
      }),
      headers: {'Referer': 'https://${appId.toLowerCase()}/'},
    );
    return controller;
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 200),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: FutureBuilder<WebViewController>(
        future: player,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('영상을 불러오지 못했어요. 아래에서 YouTube를 열어보세요.'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return WebViewWidget(controller: snapshot.requireData);
        },
      ),
    ),
  );
}
