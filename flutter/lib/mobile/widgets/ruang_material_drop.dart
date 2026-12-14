part of 'ruang_materials.dart';

/// Identity comes from the stream subscription, never from a peer-supplied ID.
class RuangTransferJob {
  const RuangTransferJob(this.session, this.id);
  final Object session;
  final int id;

  bool accepts(Object origin, Map<String, dynamic> event) =>
      session == origin && event['id']?.toString() == id.toString();

  static bool validName(String name) =>
      DownloadPaths.validName(name, windows: true) &&
      name.length <= 255 &&
      !RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]').hasMatch(name) &&
      !RegExp(r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])$',
              caseSensitive: false)
          .hasMatch(name.split('.').first.trimRight());
}

enum _DropState {
  choose,
  connecting,
  password,
  code,
  browse,
  sending,
  finished
}

/// Never pass this stream through the mobile page's gFFI event listener.
/// Its error and close handlers would also close the remote desktop.
class _DropSession extends ChangeNotifier {
  _DropSession(this.owner);
  final RuangMaterials owner;
  final _id = const Uuid().v4obj();
  late final _folders = FileFetcher(() => _id);
  _DropState state = _DropState.choose;
  FileDirectory? folder;
  String? message;
  String name = '';
  int size = 0;
  int finished = 0;
  String? source;
  bool _open = false;
  bool _closed = false;
  bool reading = false;
  RuangTransferJob? _job;
  Timer? _timeout;
  File? _temporary;
  bool get sending => state == _DropState.sending;

  void _watch() {
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 60), _failed);
  }

  void cancel() => _finish(dockLabel(
      'Transfer cancelled. Check the PC for partial files.',
      'Transfer dibatalkan. Periksa sisa berkas di PC.'));

  void _failed() => _finish(dockLabel(
      'Transfer interrupted. Check the file and permissions on the PC.',
      'Transfer terhenti. Periksa berkas dan izin di PC.'));

  void _finish(String status, {bool done = false}) {
    if (_closed) return;
    message = status;
    state = _DropState.finished;
    _close(cancel: !done);
    notifyListeners();
  }

  void _close({bool cancel = true}) {
    if (_closed) return;
    _closed = true;
    _timeout?.cancel();
    _folders.beginRemoteSession();
    if (_open) {
      unawaited(_shutdown(cancel));
    }
  }

  Future<void> _shutdown(bool cancel) async {
    final job = _job;
    try {
      if (cancel && job != null) {
        await bind.sessionCancelJob(sessionId: _id, actId: job.id);
      }
    } catch (_) {
      debugPrint('Ruang could not confirm transfer cancellation');
    } finally {
      try {
        await bind.sessionClose(sessionId: _id);
      } catch (_) {
        debugPrint('Ruang could not confirm transfer session closure');
      } finally {
        final temporary = _temporary;
        if (temporary != null) await _remove(temporary);
      }
    }
  }

  Future<void> _remove(File file) async {
    try {
      if (await file.exists()) await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // iOS can purge a temporary file before its transfer session closes.
      if (await file.exists()) {
        debugPrint('Ruang could not remove a temporary capture');
      }
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void connect() {
    if (_closed || _open || !owner.canTransfer()) return;
    state = _DropState.connecting;
    message = null;
    notifyListeners();
    try {
      final error = bind.sessionAddSync(
        sessionId: _id,
        id: owner.peerId,
        isFileTransfer: true,
        isViewCamera: false,
        isPortForward: false,
        isRdp: false,
        isTerminal: false,
        forceRelay: owner.forceRelay ?? false,
        switchUuid: '',
        password: '',
        isSharedPassword: false,
        loginMethod: '',
      );
      if (error.isNotEmpty) return _failed();
      _open = true;
      _watch();
      bind.sessionStart(sessionId: _id, id: owner.peerId).listen((event) {
        if (_closed || event is! EventToUI_Event) return;
        try {
          if (event.field0 == 'close' || !owner.canTransfer()) return _failed();
          _event(_id, jsonDecode(event.field0));
        } catch (_) {
          _failed();
        }
      }, onDone: _failed, onError: (_) => _failed());
    } catch (_) {
      _failed();
    }
  }

  Future<void> authorize(String value) async {
    final code = state == _DropState.code;
    if (_closed || (!code && state != _DropState.password) || value.isEmpty) {
      return;
    }
    if (!owner.canTransfer()) return _failed();
    state = _DropState.connecting;
    _watch();
    notifyListeners();
    try {
      if (code) {
        await bind.sessionSend2Fa(
            sessionId: _id, code: value, trustThisDevice: false);
      } else {
        await bind.sessionLogin(
            sessionId: _id,
            osUsername: '',
            osPassword: '',
            password: value,
            remember: false);
      }
    } catch (_) {
      _failed();
    }
  }

  void _event(Object origin, Map<String, dynamic> event) {
    if (_closed || origin != _id) return;
    final kind = event['name'];
    if (kind == 'close_connection' ||
        kind == 'permission' && event['file'] == 'false') {
      return _failed();
    }
    if (kind == 'msgbox') {
      final type = event['type'];
      if (type == 'input-2fa' ||
          type == 'input-password' ||
          type == 're-input-password') {
        if (sending) return _failed();
        state = type == 'input-2fa' ? _DropState.code : _DropState.password;
        _watch();
        notifyListeners();
      } else if (type == 'wait-remote-accept-nook') {
        message =
            dockLabel('Approve the transfer on PC.', 'Setujui transfer di PC.');
        notifyListeners();
      } else if (type.toString().contains('error') ||
          event['title'] == 'Connection Error') {
        _failed();
      }
    } else if (kind == 'peer_info' && state == _DropState.connecting) {
      if (event['platform'] != 'Windows' ||
          versionCmp(event['version'], '1.1.10') < 0) {
        return _finish(dockLabel('Windows with overwrite detection required.',
            'Perlu Windows yang mendukung deteksi penimpaan berkas.'));
      }
      _timeout?.cancel();
      state = _DropState.browse;
      unawaited(browse(''));
    } else if (kind == 'file_dir' && reading && event['is_local'] == 'false') {
      _folders.tryCompleteTask(event['value'], 'false');
    } else if (kind == 'job_error' && reading && event['id'] == '0') {
      _folders.tryCompleteRemoteTaskWithError('Folder unavailable');
    } else if (sending && _job?.accepts(origin, event) == true) {
      if (kind == 'job_done') {
        _finish(
            dockLabel('Transfer completed. Attach the file in the PC app.',
                'Transfer selesai. Lampirkan berkas di aplikasi PC.'),
            done: true);
      } else if (kind == 'job_error') {
        _failed();
      } else if (kind == 'override_file_confirm') {
        _finish(dockLabel('File already exists. Choose a different name.',
            'Berkas sudah ada. Pilih nama lain.'));
      } else if (kind == 'job_progress') {
        _watch();
        finished =
            double.tryParse(event['finished_size'].toString())?.toInt() ?? 0;
        notifyListeners();
      }
    }
  }

  Future<void> browse(String destination) async {
    if (_closed || reading || state != _DropState.browse) return;
    if (!owner.canTransfer()) return _failed();
    reading = true;
    message = null;
    notifyListeners();
    try {
      final result = await _folders.fetchDirectory(destination, false, true);
      if (_closed) return;
      result.format(true, sort: SortBy.name);
      folder = result;
    } catch (_) {
      message = dockLabel(
          'Cannot open this folder.', 'Folder ini tidak bisa dibuka.');
    } finally {
      reading = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> send(
      String filename, Uint8List? png, bool Function()? valid) async {
    final directory = folder;
    if (_closed || reading || state != _DropState.browse || directory == null) {
      return;
    }
    if (!owner.canTransfer() || valid?.call() == false) return _failed();
    if (!RuangTransferJob.validName(filename) ||
        directory.entries
            .any((e) => e.name.toLowerCase() == filename.toLowerCase())) {
      message = dockLabel('Choose a valid, unused Windows filename.',
          'Pilih nama berkas Windows yang valid dan belum dipakai.');
      return notifyListeners();
    }
    final destination = PathUtil.join(directory.path, filename, true);
    if (!RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(directory.path)) return _failed();
    state = _DropState.sending;
    message = null;
    name = filename;
    notifyListeners();
    _watch();
    try {
      if (png != null) {
        final dir = await Directory.systemTemp.createTemp('ruang-');
        final file = File(path.join(dir.path, 'Ruang.png'));
        try {
          await file.writeAsBytes(png);
        } finally {
          if (_closed) {
            await _remove(file);
          } else {
            _temporary = file;
          }
        }
        source = file.path;
      }
      if (_closed || source == null) return _failed();
      final type = await FileSystemEntity.type(source!, followLinks: false);
      if (type != FileSystemEntityType.file ||
          await File(source!).length() != size) {
        return _failed();
      }
      if (_closed || !owner.canTransfer() || valid?.call() == false) {
        return _failed();
      }
      final job = RuangTransferJob(_id, JobController.jobID.next());
      _job = job;
      // Same single-file upload as FileController.sendFiles, with an explicit
      // job ID and no logging of the user's source or destination paths.
      await bind.sessionSendFiles(
          sessionId: _id,
          actId: job.id,
          path: source!,
          to: destination,
          fileNum: 0,
          includeHidden: false,
          isRemote: false,
          isDir: false);
    } catch (_) {
      _failed();
    }
  }
}

class _DropPanel extends StatefulWidget {
  const _DropPanel(this.owner, {this.png, this.valid});
  final RuangMaterials owner;
  final Uint8List? png;
  final bool Function()? valid;

  @override
  State<_DropPanel> createState() => _DropPanelState();
}

class _DropPanelState extends State<_DropPanel> {
  RuangMaterials get owner => widget.owner;
  final _name = TextEditingController();
  final _secret = TextEditingController();
  late final _DropSession _session;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    if (widget.png != null && !owner.transferring) {
      owner._drop?.dispose();
      owner._drop = null;
    }
    _session = owner._drop ??= _DropSession(owner);
    if (widget.png != null) {
      _session.name = 'Ruang-${DateTime.now().millisecondsSinceEpoch}.png';
      _session.size = widget.png!.length;
    }
    _name.text = _session.name;
  }

  @override
  void dispose() {
    _name.dispose();
    _secret.dispose();
    if (!_session.sending && owner._drop == _session) {
      _session.dispose();
      owner._drop = null;
    }
    super.dispose();
  }

  Future<void> _pick(bool photo) async {
    setState(() => _picking = true);
    try {
      String? file;
      String? name;
      if (photo) {
        final image = await ImagePicker()
            .pickImage(source: ImageSource.gallery, requestFullMetadata: false);
        file = image?.path;
        name = image?.name;
      } else {
        final files = await FilePicker.platform.pickFiles();
        file = files?.files.single.path;
        name = files?.files.single.name;
      }
      if (file == null || name == null) return;
      final size = await File(file).length();
      if (!mounted || owner._route?.isCurrent != true) return;
      _session.source = file;
      _session.name = _name.text = name;
      _session.size = size;
      _session.message = null;
    } catch (_) {
      _session.message =
          dockLabel('Could not open the file.', 'Berkas tidak bisa dibuka.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _session,
        builder: (context, _) {
          final state = _session.state;
          final folder = _session.folder;
          final selected = widget.png != null || _session.source != null;
          final verify =
              state == _DropState.password || state == _DropState.code;
          final canTransfer = owner.canTransfer();
          return _Panel(
              'Quick Drop',
              ListView(children: [
                if (!canTransfer && state != _DropState.finished)
                  _notice(dockLabel('File transfer is unavailable.',
                      'Transfer berkas tidak tersedia.'))
                else if (state == _DropState.choose && !selected) ...[
                  _notice(dockLabel('Choose one item to send to Windows.',
                      'Pilih satu berkas untuk dikirim ke Windows.')),
                  ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(dockLabel('Files', 'Berkas')),
                      onTap: _picking ? null : () => _pick(false)),
                  ListTile(
                      leading: const Icon(Icons.photo_outlined),
                      title: Text(dockLabel('Photos', 'Foto')),
                      onTap: _picking ? null : () => _pick(true)),
                ] else ...[
                  if (selected ||
                      _session.sending ||
                      state == _DropState.finished)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.insert_drive_file_outlined,
                          color: _accent),
                      title: Text(_session.name,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${_session.size} ${dockLabel('bytes', 'bita')}'),
                    ),
                  if (state == _DropState.choose)
                    FilledButton(
                        onPressed: _session.connect,
                        child: Text(
                            dockLabel('Choose PC folder', 'Pilih folder PC'))),
                  if (state == _DropState.connecting) ...[
                    _notice(dockLabel('Connecting to file transfer…',
                        'Menghubungkan transfer berkas…')),
                    const LinearProgressIndicator(),
                  ],
                  if (verify) ...[
                    TextField(
                        keyboardAppearance: MediaQuery.platformBrightnessOf(context),
                        controller: _secret,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofocus: true,
                        decoration: InputDecoration(
                            labelText: state == _DropState.code
                                ? dockLabel(
                                    'Verification code', 'Kode verifikasi')
                                : dockLabel('RustDesk password',
                                    'Kata sandi RustDesk'))),
                    FilledButton(
                        onPressed: () {
                          _session.authorize(_secret.text);
                          _secret.clear();
                        },
                        child: Text(dockLabel('Connect', 'Hubungkan'))),
                  ],
                  if (state == _DropState.browse) ...[
                    TextField(
                        keyboardAppearance: MediaQuery.platformBrightnessOf(context),
                        controller: _name,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                            labelText: dockLabel('Save as', 'Simpan sebagai'))),
                    if (_session.reading) const LinearProgressIndicator(),
                    if (folder != null) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(folder.path),
                        leading: IconButton(
                          tooltip: dockLabel('Parent folder', 'Folder induk'),
                          icon: const Icon(Icons.arrow_upward_rounded),
                          onPressed: () {
                            final parent = PathUtil.dirname(folder.path, true);
                            _session
                                .browse(parent == folder.path ? '/' : parent);
                          },
                        ),
                        trailing: FilledButton(
                          onPressed: _session.reading || folder.path == '/'
                              ? null
                              : () => _session.send(
                                  _name.text, widget.png, widget.valid),
                          child: Text(dockLabel('Send', 'Kirim')),
                        ),
                      ),
                      if (_session.message != null) _notice(_session.message!),
                      for (final entry in folder.entries
                          .where((item) => item.isDirectory || item.isDrive))
                        ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(entry.name),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => _session.browse(
                                entry.isDrive ? entry.name : entry.path)),
                    ] else if (!_session.reading)
                      TextButton(
                          onPressed: () => _session.browse(''),
                          child: Text(dockLabel('Try again', 'Coba lagi'))),
                  ],
                  if (_session.sending) ...[
                    if (folder != null) Text(folder.path),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                        value: _session.size == 0
                            ? null
                            : (_session.finished / _session.size)
                                .clamp(0.0, 1.0)),
                  ],
                  if (state == _DropState.finished && folder != null)
                    Text(folder.path),
                ],
                if (_session.message != null &&
                    (state != _DropState.browse || folder == null))
                  _notice(_session.message!),
                if (_session.sending)
                  Wrap(spacing: 12, children: [
                    TextButton(
                        onPressed: _session.cancel,
                        child: Text(
                            dockLabel('Cancel transfer', 'Batalkan transfer'))),
                    TextButton(
                        onPressed: owner._dismiss,
                        child: Text(dockLabel('Minimize', 'Minimalkan'))),
                  ]),
              ]),
              close: owner._dismiss);
        },
      );
}
