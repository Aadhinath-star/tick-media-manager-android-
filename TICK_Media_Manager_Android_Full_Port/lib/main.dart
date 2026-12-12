import 'dart:io';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

const green = Color(0xFF20E879);
const bg = Color(0xFF080B09);
const panel = Color(0xFF111713);
const muted = Color(0xFF87948B);

void main() => runApp(const TickApp());

class TickApp extends StatelessWidget {
  const TickApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'TICK Media Manager',
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(primary: green, surface: panel),
      useMaterial3: true,
      appBarTheme: const AppBarTheme(backgroundColor: bg, elevation: 0),
      cardTheme: CardThemeData(color: panel, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    ),
    home: const TickShell(),
  );
}

class DownloadItem {
  DownloadItem(this.name, this.path, this.bytes);
  final String name, path;
  final int bytes;
}

class TickShell extends StatefulWidget {
  const TickShell({super.key});
  @override State<TickShell> createState() => _TickShellState();
}

class _TickShellState extends State<TickShell> {
  int tab = 0;
  final List<DownloadItem> downloads = [];
  final List<File> library = [];
  final audio = AudioPlayer();
  VideoPlayerController? video;
  String? playingName;
  bool downloading = false;
  double progress = 0;
  String status = 'Ready';
  final urlController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<File> _stateFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/tick_media_state.json');
  }

  Future<void> _loadState() async {
    try {
      final file = await _stateFile();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final savedDownloads = (data['downloads'] as List? ?? []).whereType<Map>().toList();
      final savedLibrary = (data['library'] as List? ?? []).whereType<String>().toList();
      if (!mounted) return;
      setState(() {
        downloads
          ..clear()
          ..addAll(savedDownloads.map((x) => DownloadItem(x['name'] as String, x['path'] as String, (x['bytes'] as num).toInt())).where((x) => File(x.path).existsSync()));
        library
          ..clear()
          ..addAll(savedLibrary.map((x) => File(x)).where((x) => x.existsSync()));
        status = 'Library restored';
      });
    } catch (_) {
      if (mounted) setState(() => status = 'Saved library could not be restored');
    }
  }

  Future<void> _saveState() async {
    try {
      final file = await _stateFile();
      await file.writeAsString(jsonEncode({
        'downloads': downloads.map((d) => {'name': d.name, 'path': d.path, 'bytes': d.bytes}).toList(),
        'library': library.map((f) => f.path).toList(),
      }));
    } catch (e) {
      if (mounted) setState(() => status = 'Could not save library: $e');
    }
  }

  @override
  void dispose() {
    urlController.dispose();
    audio.dispose();
    video?.dispose();
    super.dispose();
  }

  Future<Directory> _downloadDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/TICK Media/Downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> downloadUrl() async {
    final raw = urlController.text.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      setState(() => status = 'Enter a valid direct HTTP/HTTPS file URL.');
      return;
    }
    setState(() { downloading = true; progress = 0; status = 'Connecting…'; });
    try {
      final request = http.Request('GET', uri);
      final response = await http.Client().send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('Server returned ${response.statusCode}');
      }
      var name = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : 'download_${DateTime.now().millisecondsSinceEpoch}';
      name = Uri.decodeComponent(name);
      if (name.isEmpty || name == '/') name = 'download_${DateTime.now().millisecondsSinceEpoch}';
      final dir = await _downloadDir();
      final file = File('${dir.path}/$name');
      final sink = file.openWrite();
      var received = 0;
      final total = response.contentLength ?? -1;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted) setState(() {
          progress = total > 0 ? (received / total).clamp(0, 1).toDouble() : 0;
          status = total > 0 ? '${(progress * 100).toStringAsFixed(0)}% • ${_size(received)} / ${_size(total)}' : '${_size(received)} received';
        });
      }
      await sink.flush();
      await sink.close();
      if (mounted) setState(() {
        downloads.insert(0, DownloadItem(name, file.path, received));
        library.insert(0, file);
        downloading = false; progress = 1; status = 'Download complete';
        urlController.clear();
      });
      await _saveState();
    } catch (e) {
      if (mounted) setState(() { downloading = false; status = 'Download failed: $e'; });
    }
  }

  String _size(int n) {
    if (n < 1024) return '$n B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> pickFiles() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true, type: FileType.any);
    if (result == null) return;
    setState(() {
      for (final f in result.files) {
        if (f.path != null) {
          final file = File(f.path!);
          if (!library.any((x) => x.path == file.path)) library.insert(0, file);
        }
      }
      status = '${result.files.length} file(s) selected';
    });
    await _saveState();
  }

  Future<void> playFile(File file) async {
    final ext = file.path.toLowerCase().split('.').last;
    final name = file.uri.pathSegments.isEmpty ? 'Media' : file.uri.pathSegments.last;
    try {
      if (['mp3','m4a','aac','wav','flac','ogg'].contains(ext)) {
        await video?.dispose(); video = null;
        await audio.setFilePath(file.path);
        await audio.play();
        setState(() { playingName = name; tab = 3; status = 'Playing audio'; });
      } else if (['mp4','mov','mkv','webm','avi'].contains(ext)) {
        await audio.stop();
        await video?.dispose();
        final controller = VideoPlayerController.file(file);
        video = controller;
        await controller.initialize();
        await controller.play();
        setState(() { playingName = name; tab = 3; status = 'Playing video'; });
      } else {
        setState(() => status = 'This file type is not playable in the built-in player.');
      }
    } catch (e) {
      setState(() => status = 'Could not open media: $e');
    }
  }

  void notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _home(),
      _downloads(),
      _libraryPage(),
      _playerPage(),
      _studioPage(),
      _toolsPage(),
      _settingsPage(),
    ];
    const labels = ['Home','Downloads','Library','Player','Studio','Tools','Settings'];
    const icons = [Icons.grid_view_rounded,Icons.download_rounded,Icons.folder_rounded,Icons.play_circle_fill_rounded,Icons.auto_awesome,Icons.tune_rounded,Icons.settings_rounded];
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(width: 34,height: 34,decoration: BoxDecoration(color: green,borderRadius: BorderRadius.circular(10)),child: const Icon(Icons.play_arrow_rounded,color: Colors.black,size: 26)),
          const SizedBox(width: 10),
          const Text('TICK',style: TextStyle(fontWeight: FontWeight.w900,letterSpacing: 2)),
          const SizedBox(width: 6),
          const Text('MEDIA MANAGER',style: TextStyle(fontSize: 12,color: muted,fontWeight: FontWeight.w600)),
        ]),
        actions: [IconButton(onPressed: pickFiles, icon: const Icon(Icons.add_to_drive_rounded,color: green), tooltip: 'Import media')],
      ),
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        backgroundColor: const Color(0xFF0D120F),
        indicatorColor: green.withOpacity(.16),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: List.generate(labels.length, (i) => NavigationDestination(icon: Icon(icons[i]), selectedIcon: Icon(icons[i],color: green), label: labels[i])),
      ),
    );
  }

  Widget _home() => ListView(padding: const EdgeInsets.all(18), children: [
    const Text('YOUR MEDIA, UNDER CONTROL.',style: TextStyle(color: muted,fontSize: 11,letterSpacing: 2,fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    const Text('Welcome to TICK.',style: TextStyle(fontSize: 28,fontWeight: FontWeight.w900)),
    const SizedBox(height: 18),
    _downloadCard(),
    const SizedBox(height: 16),
    Row(children: [
      Expanded(child: _statCard('DOWNLOADS','${downloads.length}',Icons.download_rounded)),
      const SizedBox(width: 10),
      Expanded(child: _statCard('LIBRARY','${library.length}',Icons.video_library_rounded)),
    ]),
    const SizedBox(height: 18),
    const Text('WORKSPACE',style: TextStyle(fontWeight: FontWeight.bold,letterSpacing: 1.5)),
    const SizedBox(height: 10),
    GridView.count(shrinkWrap: true,physics: const NeverScrollableScrollPhysics(),crossAxisCount: 2,mainAxisSpacing: 10,crossAxisSpacing: 10,childAspectRatio: 1.55,children: [
      _tile('Media Player','Play local media',Icons.play_circle_outline,() => setState(() => tab=3)),
      _tile('Media Library','Browse your files',Icons.video_library,() => setState(() => tab=2)),
      _tile('Creative Studio','Creative tools',Icons.auto_awesome,() => setState(() => tab=4)),
      _tile('File Inspector','View file details',Icons.info_outline,() => setState(() => tab=5)),
    ]),
    const SizedBox(height: 20),
    Text(status,style: const TextStyle(color: muted,fontSize: 12)),
    const SizedBox(height: 14),
    const Center(child: Text('© 2026 · Made by Aadhi',style: TextStyle(color: muted,fontSize: 11))),
  ]);

  Widget _downloadCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(gradient: LinearGradient(colors:[const Color(0xFF14251B),panel],begin: Alignment.topLeft,end: Alignment.bottomRight),border: Border.all(color: green.withOpacity(.25)),borderRadius: BorderRadius.circular(20)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
      const Row(children:[Icon(Icons.bolt,color:green),SizedBox(width:8),Text('QUICK DOWNLOAD',style:TextStyle(fontWeight:FontWeight.bold,letterSpacing:1))]),
      const SizedBox(height: 12),
      TextField(controller:urlController,decoration:InputDecoration(hintText:'Paste a direct media file URL',filled:true,fillColor:bg,border:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide.none),prefixIcon:const Icon(Icons.link,color:muted))),
      const SizedBox(height: 12),
      SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:downloading?null:downloadUrl,icon:const Icon(Icons.download),label:Text(downloading?'Downloading…':'Download file'),style:FilledButton.styleFrom(backgroundColor:green,foregroundColor:Colors.black,padding:const EdgeInsets.symmetric(vertical:14)))),
      if (downloading) ...[const SizedBox(height:12),LinearProgressIndicator(value:progress==0?null:progress,color:green,backgroundColor:bg),],
      const SizedBox(height: 8),
      Text(status,style:const TextStyle(color:muted,fontSize:11)),
    ]),
  );

  Widget _statCard(String title,String value,IconData icon)=>Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(18)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:green),const SizedBox(height:12),Text(value,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),Text(title,style:const TextStyle(color:muted,fontSize:10,letterSpacing:1.2))]));
  Widget _tile(String title,String sub,IconData icon,VoidCallback tap)=>InkWell(onTap:tap,borderRadius:BorderRadius.circular(18),child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(18),border:Border.all(color:Colors.white.withOpacity(.04))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Icon(icon,color:green,size:25),const SizedBox(height:9),Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),Text(sub,style:const TextStyle(color:muted,fontSize:10))])));

  Widget _downloads() => ListView(padding:const EdgeInsets.all(18),children:[
    _heading('Downloads','Files saved by TICK'),
    if(downloads.isEmpty) _empty('No downloads yet','Paste a direct file URL on Home to begin.'),
    ...downloads.map((d)=>_fileTile(File(d.path),d.bytes)),
  ]);

  Widget _libraryPage() => ListView(padding:const EdgeInsets.all(18),children:[
    Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[_heading('Media Library','Local media on this device'),IconButton(onPressed:pickFiles,icon:const Icon(Icons.add,color:green))]),
    if(library.isEmpty) _empty('Your library is empty','Import audio or video files from your device.'),
    ...library.map((f)=>_fileTile(f, f.existsSync()?f.lengthSync():0)),
  ]);

  Widget _fileTile(File file,int bytes) {
    final name=file.uri.pathSegments.isEmpty?file.path:file.uri.pathSegments.last;
    final ext=name.contains('.')?name.split('.').last.toUpperCase():'FILE';
    return Card(
      child: ListTile(
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: green.withOpacity(.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.perm_media, color: green),
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('$ext • ${_size(bytes)}', style: const TextStyle(color: muted, fontSize: 11)),
        onTap: () => playFile(file),
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'play') playFile(file);
            if (v == 'remove') {
              setState(() { library.removeWhere((x) => x.path == file.path); downloads.removeWhere((x) => x.path == file.path); });
              _saveState();
            }
            if (v == 'delete') {
              showDialog(context: context, builder: (dialogContext) => AlertDialog(
                title: const Text('Delete this file?'),
                content: Text('This will permanently delete $name from device storage.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
                  FilledButton(onPressed: () async {
                    Navigator.pop(dialogContext);
                    try { if (await file.exists()) await file.delete();
                      if (mounted) setState(() { library.removeWhere((x) => x.path == file.path); downloads.removeWhere((x) => x.path == file.path); status = 'File deleted'; });
                      await _saveState();
                    } catch (e) { notify('Delete failed: $e'); }
                  }, child: const Text('Delete')),
                ],
              ));
            }
            if (v == 'info') {
              showDialog(
                context: context,
                builder: (_) => AlertDialog(
                  title: Text(name),
                  content: Text('Path: ${file.path}\\nSize: ${_size(bytes)}\\nExists: ${file.existsSync()}'),
                ),
              );
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'play', child: Text('Open in player')),
            PopupMenuItem(value: 'info', child: Text('File information')),
            PopupMenuItem(value: 'remove', child: Text('Remove from library')),
            PopupMenuItem(value: 'delete', child: Text('Delete file from device')),
          ],
        ),
      ),
    );
  }

  Widget _playerPage() => ListView(padding:const EdgeInsets.all(18),children:[
    _heading('Media Player','Play audio and video stored on your device'),
    Container(height:220,decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(20)),alignment:Alignment.center,child:video!=null&&video!.value.isInitialized?ClipRRect(borderRadius:BorderRadius.circular(20),child:AspectRatio(aspectRatio:video!.value.aspectRatio,child:VideoPlayer(video!))):Column(mainAxisAlignment:MainAxisAlignment.center,children:[const Icon(Icons.graphic_eq,color:green,size:60),const SizedBox(height:10),Text(playingName??'Nothing playing',style:const TextStyle(color:muted))])),
    if(video!=null&&video!.value.isInitialized)...[
      const SizedBox(height:12),
      VideoProgressIndicator(video!,allowScrubbing:true,colors:const VideoProgressColors(playedColor:Colors.red,bufferedColor:muted,backgroundColor:panel)),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:[IconButton(onPressed:()=>setState(()=>video!.value.isPlaying?video!.pause():video!.play()),icon:Icon(video!.value.isPlaying?Icons.pause_circle:Icons.play_circle,color:green,size:42)),IconButton(onPressed:()=>video!.seekTo(Duration.zero),icon:const Icon(Icons.replay_rounded))]),
    ],
    const SizedBox(height:12),
    StreamBuilder<PlayerState>(stream:audio.playerStateStream,builder:(context,s){final playing=s.data?.playing??false;return Card(child:ListTile(leading:const Icon(Icons.music_note,color:green),title:Text(playingName??'Audio player'),subtitle:const Text('Audio playback controls'),trailing:IconButton(icon:Icon(playing?Icons.pause:Icons.play_arrow,color:green),onPressed:()=>playing?audio.pause():audio.play())));}),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:pickFiles,icon:const Icon(Icons.folder_open),label:const Text('Choose media file'),style:FilledButton.styleFrom(backgroundColor:green,foregroundColor:Colors.black)),
    const SizedBox(height:10),
    StreamBuilder<Duration?>(stream:audio.durationStream,builder:(c,d)=>StreamBuilder<Duration>(stream:audio.positionStream,builder:(c,p){final dur=d.data??Duration.zero;final pos=p.data??Duration.zero;final max=dur.inMilliseconds.toDouble();return Column(children:[Slider(value:max>0?pos.inMilliseconds.clamp(0,dur.inMilliseconds).toDouble():0,max:max>0?max:1,onChanged:(v)=>audio.seek(Duration(milliseconds:v.toInt())),activeColor:Colors.red),Text('${_time(pos)} / ${_time(dur)}',style:const TextStyle(color:muted,fontSize:11))]);})),
  ]);

  String _time(Duration d)=>'${d.inMinutes.remainder(60).toString().padLeft(2,'0')}:${d.inSeconds.remainder(60).toString().padLeft(2,'0')}';

  Widget _studioPage()=>ListView(padding:const EdgeInsets.all(18),children:[
    _heading('Creative Studio','Android tools and upcoming modules'),
    _module('Image Studio','Prepare and organize images',Icons.image_outlined,'Image editing pipeline is not connected yet.'),
    _module('AI Image Generator','Generate images with an online provider',Icons.auto_awesome,'Requires a provider API and secure key storage.'),
    _module('Karaoke Studio','Vocals and instrumental workflows',Icons.mic_none,'Demucs separation is not included in this Android build.'),
    _module('Media Converter','Convert audio and video formats',Icons.swap_horiz,'A mobile FFmpeg engine still needs to be integrated.'),
  ]);

  Widget _toolsPage()=>ListView(padding:const EdgeInsets.all(18),children:[
    _heading('Tools','Device-friendly utilities'),
    _module('File Inspector','Basic file details',Icons.info_outline,'Open a file from Library to inspect its path, type and size.'),
    _module('Storage Manager','Review app storage',Icons.storage,'Downloads are stored in the app-private TICK Media folder.'),
    _module('Backup & Restore','Protect your TICK data',Icons.backup_outlined,'Backup/restore is planned; no backup is created in this build.'),
    _module('Plugin System','Extend TICK',Icons.extension,'Desktop Python plugins cannot run on Android; an Android plugin API is not implemented.'),
    _module('Portable USB Mode','Use TICK from a USB drive',Icons.usb,'Not available on Android.'),
    _module('Adobe Integration','Premiere Pro / After Effects',Icons.movie_creation_outlined,'Windows desktop integration is not applicable on Android.'),
  ]);

  Widget _settingsPage()=>ListView(padding:const EdgeInsets.all(18),children:[
    _heading('Settings','TICK Media Manager'),
    _module('Appearance','Black and green theme',Icons.palette_outlined,'Current theme: Black Glass + TICK Green.'),
    _module('Download location','App-private storage',Icons.folder_open,'Android stores downloads inside the app sandbox.'),
    _module('About TICK','Version 1.0.0',Icons.info_outline,'© 2026 · Made by Aadhi'),
    const SizedBox(height:16),
    const Text('This Android edition is a native Flutter port, not the Windows Python app running inside Android.',style:TextStyle(color:muted,fontSize:12)),
  ]);

  Widget _heading(String title,String subtitle)=>Padding(padding:const EdgeInsets.only(bottom:18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900)),const SizedBox(height:4),Text(subtitle,style:const TextStyle(color:muted,fontSize:12))]));
  Widget _empty(String title,String sub)=>Container(padding:const EdgeInsets.all(26),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(18)),child:Column(children:[const Icon(Icons.inbox_rounded,color:muted,size:36),const SizedBox(height:10),Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:4),Text(sub,textAlign:TextAlign.center,style:const TextStyle(color:muted,fontSize:11))]));
  Widget _module(String title,String sub,IconData icon,String note)=>Card(child:ListTile(leading:Icon(icon,color:green,size:26),title:Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text(sub,style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_right,color:muted),onTap:()=>notify(note)));
}
