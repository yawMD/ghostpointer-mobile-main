import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phone_model.dart';
import '../services/remote_link.dart';
import '../ui/screen_picture.dart';

/// Everything the agent looked at and did in this task, in order: swipe or scrub through it, or
/// play it. New pictures join the end while it's open; at the end it follows them live.
class SlideshowScreen extends StatefulWidget {
  const SlideshowScreen({super.key, required this.link, required this.initialIndex});
  final RemoteLink link;
  final int initialIndex;

  @override
  State<SlideshowScreen> createState() => _SlideshowScreenState();
}

class _SlideshowScreenState extends State<SlideshowScreen> {
  late final PageController _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  Timer? _player;
  int _knownCount = 0;

  @override
  void initState() {
    super.initState();
    _knownCount = widget.link.model.value.visibleSlides.length;
    widget.link.model.addListener(_followLive);
  }

  @override
  void dispose() {
    widget.link.model.removeListener(_followLive);
    _player?.cancel();
    _pages.dispose();
    super.dispose();
  }

  /// Watching the newest picture: move on to each new one as it arrives.
  void _followLive() {
    final count = widget.link.model.value.visibleSlides.length;
    final wasAtEnd = _index >= _knownCount - 1;
    _knownCount = count;
    if (wasAtEnd && count > 0 && _player == null && _pages.hasClients) _pages.animateToPage(count - 1, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _togglePlay(int count) {
    if (_player != null) {
      _player!.cancel();
      setState(() => _player = null);
      return;
    }
    if (_index >= count - 1) _pages.jumpToPage(0);
    setState(() {
      _player = Timer.periodic(const Duration(milliseconds: 1600), (timer) {
        final total = widget.link.model.value.visibleSlides.length;
        if (_index >= total - 1) {
          timer.cancel();
          setState(() => _player = null);
          return;
        }
        _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhoneModel>(
    valueListenable: widget.link.model,
    builder: (context, model, _) {
      final slides = model.visibleSlides;
      final text = Theme.of(context).textTheme;
      if (slides.isEmpty) return Scaffold(appBar: AppBar(), body: const Center(child: Text('No pictures yet.')));
      final index = _index.clamp(0, slides.length - 1);
      final pointer = slides[index].pointer;
      return Scaffold(
        appBar: AppBar(title: Text('Step ${index + 1} of ${slides.length}')),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: slides.length,
                  onPageChanged: (value) => setState(() => _index = value),
                  itemBuilder: (context, at) => Center(
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ScreenPicture(slide: slides[at], from: pointBefore(slides, at))),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Text(pointer?.label ?? 'Looked at the screen', style: text.titleMedium, textAlign: TextAlign.center),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                child: Row(
                  children: [
                    IconButton(tooltip: _player == null ? 'Play' : 'Pause', onPressed: () => _togglePlay(slides.length), icon: Icon(_player == null ? Icons.play_arrow : Icons.pause)),
                    Expanded(
                      child: Slider(
                        value: index.toDouble(),
                        max: (slides.length - 1).toDouble().clamp(0, double.infinity),
                        divisions: slides.length > 1 ? slides.length - 1 : null,
                        onChanged: slides.length > 1 ? (value) => _pages.jumpToPage(value.round()) : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
