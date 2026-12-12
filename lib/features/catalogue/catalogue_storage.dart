import 'dart:io';

import 'package:flutter/services.dart';

enum CatalogueStorageEntry { response, budget, initialized, requestHistory }

abstract interface class CatalogueStorage {
  Future<String?> read(CatalogueStorageEntry entry);
  Future<void> write(CatalogueStorageEntry entry, String value);
  Future<T> withRequestLock<T>(Future<T> Function() operation);
}

/// Separate files let a damaged response be discarded without resetting limits.
class FileCatalogueStorage implements CatalogueStorage {
  FileCatalogueStorage(Future<Directory> Function() directory)
    : _directory = directory,
      _markerChannel = null;

  FileCatalogueStorage.android()
    : _directory = _androidDirectory,
      _markerChannel = _androidChannel;

  FileCatalogueStorage.guestDemo()
    : _directory = guestDirectory,
      _markerChannel = null;

  static const _androidChannel = MethodChannel('jmc/catalogue_storage');

  final Future<Directory> Function() _directory;
  final MethodChannel? _markerChannel;
  static final _activeDirectories = <String>{};

  static Future<Directory> _androidDirectory() => _directoryFor('directory');

  static Future<Directory> guestDirectory() => _directoryFor('guestDirectory');

  static Future<Directory> articleDirectory() =>
      _directoryFor('articleDirectory');

  static Future<Directory> _directoryFor(String method) async {
    final path = await _androidChannel.invokeMethod<String>(method);
    if (path == null || path.isEmpty) {
      throw const FileSystemException('Catalogue storage unavailable');
    }
    return Directory(path);
  }

  Future<Directory> _openDirectory() async {
    final directory = await _directory();
    await directory.create(recursive: true);
    return directory;
  }

  Future<File> _file(CatalogueStorageEntry entry) async {
    final directory = await _openDirectory();
    return File('${directory.path}/${entry.name}.json');
  }

  @override
  Future<T> withRequestLock<T>(Future<T> Function() operation) async {
    final directory = await _openDirectory();
    final path = await directory.resolveSymbolicLinks();
    if (!_activeDirectories.add(path)) {
      throw const FileSystemException('Catalogue storage already in use');
    }
    try {
      final lock = await File('$path/request.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.exclusive);
        return await operation();
      } finally {
        await lock.close();
      }
    } finally {
      _activeDirectories.remove(path);
    }
  }

  @override
  Future<String?> read(CatalogueStorageEntry entry) async {
    final channel = _markerChannel;
    if (entry == CatalogueStorageEntry.initialized && channel != null) {
      return channel.invokeMethod<String>('readInitializationMarker');
    }
    final directory = await _directory();
    final file = File('${directory.path}/${entry.name}.json');
    try {
      return await file.readAsString();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> write(CatalogueStorageEntry entry, String value) async {
    final channel = _markerChannel;
    if (entry == CatalogueStorageEntry.initialized && channel != null) {
      final written = await channel.invokeMethod<bool>(
        'writeInitializationMarker',
        value,
      );
      if (written != true) {
        throw const FileSystemException(
          'Catalogue initialization marker unavailable',
        );
      }
      return;
    }
    final file = await _file(entry);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(value, flush: true);
    await temporary.rename(file.path);
  }
}
