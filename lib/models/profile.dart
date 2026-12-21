// ignore_for_file: invalid_annotation_target
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flclashx/clash/core.dart';
import 'package:flclashx/common/common.dart';
import 'package:flclashx/enum/enum.dart';
import 'package:flclashx/utils/device_info_service.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'clash_config.dart';

part 'generated/profile.freezed.dart';
part 'generated/profile.g.dart';

typedef SelectedMap = Map<String, String>;

@freezed
class SubscriptionInfo with _$SubscriptionInfo {
  const factory SubscriptionInfo({
    @Default(0) int upload,
    @Default(0) int download,
    @Default(0) int total,
    @Default(0) int expire,
  }) = _SubscriptionInfo;

  factory SubscriptionInfo.fromJson(Map<String, Object?> json) =>
      _$SubscriptionInfoFromJson(json);

  factory SubscriptionInfo.formHString(String? info) {
    if (info == null) return const SubscriptionInfo();
    final list = info.split(";");
    final map = <String, int?>{};
    for (final i in list) {
      final keyValue = i.trim().split("=");
      if (keyValue.length < 2) continue;
      map[keyValue[0]] = int.tryParse(keyValue[1]);
    }
    return SubscriptionInfo(
      upload: map["upload"] ?? 0,
      download: map["download"] ?? 0,
      total: map["total"] ?? 0,
      expire: map["expire"] ?? 0,
    );
  }
}

@freezed
class Profile with _$Profile {
  const factory Profile({
    required String id,
    String? label,
    String? currentGroupName,
    @Default("") String url,
    DateTime? lastUpdateDate,
    required Duration autoUpdateDuration,
    SubscriptionInfo? subscriptionInfo,
    @Default(true) bool autoUpdate,
    @Default({}) SelectedMap selectedMap,
    @Default({}) Set<String> unfoldSet,
    @Default(OverrideData()) OverrideData overrideData,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool isUpdating,
    @Default({}) Map<String, String> providerHeaders,
    @Default(null) String? userAgent,
  }) = _Profile;

  factory Profile.fromJson(Map<String, Object?> json) =>
      _$ProfileFromJson(json);

  factory Profile.normal({
    String? label,
    String url = '',
  }) => Profile(
      label: label,
      url: url,
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      autoUpdateDuration: defaultUpdateDuration,
    );
}

class CustomProxy {
  const CustomProxy({
    required this.id,
    required this.name,
    required this.config,
    this.enabled = true,
    this.groups = const [],
    this.sourceUri,
  });

  factory CustomProxy.fromJson(Map<String, dynamic> json) => CustomProxy(
        id: json['id'] as String,
        name: json['name'] as String,
        config: Map<String, dynamic>.from(
          json['config'] as Map? ?? const {},
        ),
        enabled: json['enabled'] as bool? ?? true,
        groups: (json['groups'] as List<dynamic>?)
                ?.map((e) => e as String)
                .toList() ??
            const [],
        sourceUri: json['sourceUri'] as String?,
      );

  final String id;
  final String name;
  final Map<String, dynamic> config;
  final bool enabled;
  final List<String> groups;
  final String? sourceUri;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'config': config,
        'enabled': enabled,
        'groups': groups,
        'sourceUri': sourceUri,
      };

  CustomProxy copyWith({
    String? id,
    String? name,
    Map<String, dynamic>? config,
    bool? enabled,
    List<String>? groups,
    String? sourceUri,
  }) =>
      CustomProxy(
        id: id ?? this.id,
        name: name ?? this.name,
        config: config ?? this.config,
        enabled: enabled ?? this.enabled,
        groups: groups ?? this.groups,
        sourceUri: sourceUri ?? this.sourceUri,
      );

  static const _equality = DeepCollectionEquality();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomProxy &&
          other.id == id &&
          other.name == name &&
          _equality.equals(other.config, config) &&
          other.enabled == enabled &&
          _equality.equals(other.groups, groups) &&
          other.sourceUri == sourceUri);

  @override
  int get hashCode => Object.hash(
        id,
        name,
        _equality.hash(config),
        enabled,
        _equality.hash(groups),
        sourceUri,
      );
}

@freezed
class OverrideData with _$OverrideData {
  const factory OverrideData({
    @Default(false) bool enable,
    @Default(OverrideRule()) OverrideRule rule,
    @Default([]) List<CustomProxy> proxies,
  }) = _OverrideData;

  factory OverrideData.fromJson(Map<String, Object?> json) =>
      _$OverrideDataFromJson(json);
}

extension OverrideDataExt on OverrideData {
  List<String> get runningRule {
    if (!enable) {
      return [];
    }
    return rule.rules.map((item) => item.value).toList();
  }
}

@freezed
class OverrideRule with _$OverrideRule {
  const factory OverrideRule({
    @Default(OverrideRuleType.added) OverrideRuleType type,
    @Default([]) List<Rule> overrideRules,
    @Default([]) List<Rule> addedRules,
  }) = _OverrideRule;

  factory OverrideRule.fromJson(Map<String, Object?> json) =>
      _$OverrideRuleFromJson(json);
}

extension OverrideRuleExt on OverrideRule {
  List<Rule> get rules => switch (type == OverrideRuleType.override) {
        true => overrideRules,
        false => addedRules,
      };

  OverrideRule updateRules(List<Rule> Function(List<Rule> rules) builder) {
    if (type == OverrideRuleType.added) {
      return copyWith(addedRules: builder(addedRules));
    }
    return copyWith(overrideRules: builder(overrideRules));
  }
}

extension ProfilesExt on List<Profile> {
  Profile? getProfile(String? profileId) {
    final index = indexWhere((profile) => profile.id == profileId);
    return index == -1 ? null : this[index];
  }
}

extension ProfileExtension on Profile {
  ProfileType get type =>
      url.isEmpty == true ? ProfileType.file : ProfileType.url;

  bool get realAutoUpdate => url.isEmpty == true ? false : autoUpdate;

  Future<void> checkAndUpdate() async {
    final isExists = await check();
    if (!isExists) {
      if (url.isNotEmpty && realAutoUpdate) {
        await update();
      }
    }
  }

  Future<bool> check() async {
    final profilePath = await appPath.getProfilePath(id);
    return File(profilePath).exists();
  }

  Future<File> getFile() async {
    final path = await appPath.getProfilePath(id);
    final file = File(path);
    final isExists = await file.exists();
    if (!isExists) {
      await file.create(recursive: true);
    }
    return file;
  }

  Future<int> get profileLastModified async {
    final file = await getFile();
    return (await file.lastModified()).microsecondsSinceEpoch;
  }

  Future<Profile> update({bool shouldSendHeaders = true}) async {
    final headers = <String, dynamic>{};

    if (shouldSendHeaders) {
      final deviceInfoService = DeviceInfoService();
      final details = await deviceInfoService.getDeviceDetails();

      if (details.hwid != null) headers['x-hwid'] = details.hwid;
      if (details.os != null) headers['x-device-os'] = details.os;
      if (details.osVersion != null) headers['x-ver-os'] = details.osVersion;
      if (details.model != null) headers['x-device-model'] = details.model;
    }

    Response<Uint8List> response;
    final customUa = userAgent?.trim();
    if (customUa != null && customUa.isNotEmpty) {
      response = await request.getFileResponseForUrl(
        url,
        headers: headers.isNotEmpty ? headers : null,
        userAgent: customUa,
      );
    } else {
      try {
        response = await request.getFileResponseForUrl(
          url,
          headers: headers.isNotEmpty ? headers : null,
        );
      } on DioException catch (e) {
        // Some Remnawave panels serve the subscription to the Happ client only
        // and answer 4xx to everyone else; retry as Happ (Xray JSON comes back).
        const retryStatuses = {400, 403, 404, 406, 426};
        if (!retryStatuses.contains(e.response?.statusCode)) rethrow;
        response = await request.getFileResponseForUrl(
          url,
          headers: headers.isNotEmpty ? headers : null,
          userAgent: XrayConverter.happUserAgent,
        );
      }
    }

    final disposition = response.headers.value("content-disposition");
    final userinfo = response.headers.value('subscription-userinfo');
    
    final initialData = response.data;
    if (initialData == null) {
      throw Exception("Failed to get profile data from response.");
    }
    var responseData = initialData;
    var text = utf8.decode(responseData, allowMalformed: true);
    if ((customUa == null || customUa.isEmpty) &&
        XrayConverter.looksLikeIncompatibleStub(text)) {
      try {
        final retryResponse = await request.getFileResponseForUrl(
          url,
          headers: headers.isNotEmpty ? headers : null,
          userAgent: XrayConverter.happUserAgent,
        );
        final retryData = retryResponse.data;
        if (retryData != null) {
          final retryText = utf8.decode(retryData, allowMalformed: true);
          if (!XrayConverter.looksLikeIncompatibleStub(retryText)) {
            response = retryResponse;
            responseData = retryData;
            text = retryText;
          }
        }
      } catch (_) {
        // Keep the original response if the Happ retry fails.
      }
    }
    if (XrayConverter.isXrayJson(text)) {
      responseData = utf8.encode(XrayConverter.convert(text));
    }

    final providerHeaders = <String, String>{};
    
    final headersToCollect = [
      'announce',
      'support-url', 
      'profile-update-interval',
      'x-hwid-max-devices-reached',
      'x-hwid-not-supported',
    ];
    
    for (final headerName in headersToCollect) {
      final value = response.headers.value(headerName);
      if (value != null && value.isNotEmpty) {
        providerHeaders[headerName] = value;
      }
    }
    
    response.headers.forEach((name, values) {
      if (name.toLowerCase().startsWith('flclashx-') && values.isNotEmpty) {
        providerHeaders[name.toLowerCase()] = values.first;
      }
    });
    
    Duration? durationFromHeader;
    final updateIntervalHeader = providerHeaders['profile-update-interval'];
    if (updateIntervalHeader != null) {
      final hours = int.tryParse(updateIntervalHeader);
      if (hours != null && hours > 0) {
        durationFromHeader = Duration(hours: hours);
      }
    }

    String updatedUrl = url;
    final newDomain = providerHeaders['flclashx-newdomain'];
    if (newDomain != null && newDomain.isNotEmpty) {
      final currentUri = Uri.tryParse(url);
      if (currentUri != null && currentUri.host != newDomain) {
        updatedUrl = currentUri.replace(host: newDomain).toString();
      }
    }

    return copyWith(
      url: updatedUrl,
      label: label ?? utils.getFileNameForDisposition(disposition) ?? id,
      subscriptionInfo: SubscriptionInfo.formHString(userinfo),
      autoUpdateDuration: durationFromHeader ?? autoUpdateDuration,
      providerHeaders: providerHeaders,
    ).saveFile(responseData);
  }

  Future<Profile> saveFile(Uint8List bytes) async {
    final message = await clashCore.validateConfig(utf8.decode(bytes));
    if (message.isNotEmpty) {
      throw message;
    }
    final file = await getFile();
    await file.writeAsBytes(bytes);
    return copyWith(lastUpdateDate: DateTime.now());
  }

  Future<Profile> saveFileWithString(String value) async {
    final message = await clashCore.validateConfig(value);
    if (message.isNotEmpty) {
      throw message;
    }
    final file = await getFile();
    await file.writeAsString(value);
    return copyWith(lastUpdateDate: DateTime.now());
  }
}
