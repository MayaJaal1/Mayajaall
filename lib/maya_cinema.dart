part of 'main.dart';

/// Preparation shares the same job as the ten-second preview.
class MayaCinemaPreparation extends StatefulWidget {
  final Uri source;
  final String audioLanguage;
  final ValueChanged<MayaCinemaMedia> onResolved;
  final ValueChanged<String> onFailed;
  const MayaCinemaPreparation({super.key, required this.source, required this.onResolved, required this.onFailed,this.audioLanguage=''});
  @override State<MayaCinemaPreparation> createState() => _MayaCinemaPreparationState();
}
class _MayaCinemaPreparationState extends State<MayaCinemaPreparation> {
  late final MayaCinemaSession session = MayaCinemaSession.prepare(widget.source,audioLanguage:widget.audioLanguage);
  @override void initState() {
    super.initState();
    session.media.then((value) { if (mounted) widget.onResolved(value); }, onError: (Object error) {
      if (mounted) widget.onFailed(error is MayaCinemaSourceException ? error.message : 'This video could not be prepared. Please retry.');
    });
  }
  @override Widget build(BuildContext context) => ValueListenableBuilder<String>(valueListenable: session.status,
    builder: (_, status, __) => ColoredBox(color: AppThemes.kBg, child: ProfessionalLoader(message: status)));
}
