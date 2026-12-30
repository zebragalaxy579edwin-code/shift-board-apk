import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const ShiftBoardApp());
}

enum ScheduleStatus { unscheduled, scheduling, scheduled }

enum PngSaveOutcome { saved, permissionDenied, failed }

class PngSaveResult {
  final PngSaveOutcome outcome;
  final String? location;
  final String? errorMessage;

  const PngSaveResult._(this.outcome, {this.location, this.errorMessage});

  const PngSaveResult.saved(String location)
    : this._(PngSaveOutcome.saved, location: location);

  const PngSaveResult.permissionDenied()
    : this._(PngSaveOutcome.permissionDenied);

  const PngSaveResult.failed(String message)
    : this._(PngSaveOutcome.failed, errorMessage: message);
}

typedef GallerySaveCallback =
    Future<PngSaveResult> Function(Uint8List pngBytes, String fileName);

class ShiftBoardApp extends StatelessWidget {
  const ShiftBoardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '海樂軒排班白板V0.5',
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW'), Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const LoginGatePage(),
    );
  }
}

class SavedBranchSession {
  static const String defaultPin = '1234';
  static const List<String> supportedBranches = ['菜園旗艦店'];
  static const List<String> departments = ['外場', '內場'];
  static const List<String> gardenFlagshipSupervisors = [
    'Ricky-紳哥',
    '吳傳民',
    '白勝安',
  ];

  static String normalizeBranch(String rawBranch) => '菜園旗艦店';
  static List<String> supervisorsForBranch(String rawBranch) =>
      gardenFlagshipSupervisors;

  static String branchName = '菜園旗艦店';
  static String department = '外場';
  static String operatorName = 'Ricky-紳哥';
  static String presetId = 'lunch';
  static DateTime selectedDate = _defaultDateForPreset('lunch');
  static bool rememberBranch = true;

  static DateTime _defaultDateForPreset(String id) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return id == 'dinner' ? today : today.add(const Duration(days: 1));
  }

  static final Map<String, String> branchPins = <String, String>{
    '菜園旗艦店': '1234',
  };
  static final Set<String> verifiedBranches = <String>{};

  static String pinForBranch(String rawBranch) =>
      branchPins[normalizeBranch(rawBranch)] ?? defaultPin;

  static void setPinForBranch(String rawBranch, String newPin) {
    final key = normalizeBranch(rawBranch);
    branchPins[key] = newPin.trim();
    verifiedBranches.remove(key);
  }

  static bool isBranchVerified(String rawBranch) =>
      verifiedBranches.contains(normalizeBranch(rawBranch));

  static void markBranchVerified(String rawBranch) {
    verifiedBranches.add(normalizeBranch(rawBranch));
  }
}

class StaffSnapshot {
  final String name;
  final List<String> roles;
  final int colorValue;
  final String? coverName;

  const StaffSnapshot({
    required this.name,
    required this.roles,
    required this.colorValue,
    this.coverName,
  });
}

class ShiftBoardSnapshot {
  final String branch;
  final String department;
  final DateTime date;
  final List<String> timeSlots;
  final Map<String, List<StaffSnapshot>> board;
  final int lunchCount;
  final int nightCount;
  final String headerSlotTime;
  final DateTime savedAt;

  const ShiftBoardSnapshot({
    required this.branch,
    required this.department,
    required this.date,
    required this.timeSlots,
    required this.board,
    required this.lunchCount,
    required this.nightCount,
    required this.headerSlotTime,
    required this.savedAt,
  });
}

class ShiftBoardStorage {
  static const int maxRetainedDays = 8;
  static final Map<String, ShiftBoardSnapshot> _snapshots =
      <String, ShiftBoardSnapshot>{};

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _groupKey(String branch, String department) =>
      '${SavedBranchSession.normalizeBranch(branch)}|$department';

  static String _buildKey(String branch, String department, DateTime date) {
    final normDate = dateOnly(date);
    final y = normDate.year.toString().padLeft(4, '0');
    final m = normDate.month.toString().padLeft(2, '0');
    final d = normDate.day.toString().padLeft(2, '0');
    return '${_groupKey(branch, department)}|$y-$m-$d';
  }

  static Future<void> init() async {
    pruneExpired();
  }

  static void pruneExpired({DateTime? referenceDate}) {
    final today = dateOnly(referenceDate ?? DateTime.now());
    _snapshots.removeWhere((_, snap) {
      final diff = today.difference(dateOnly(snap.date)).inDays.abs();
      return diff >= maxRetainedDays;
    });

    final grouped = <String, List<MapEntry<String, ShiftBoardSnapshot>>>{};
    for (final entry in _snapshots.entries) {
      final gKey = _groupKey(entry.value.branch, entry.value.department);
      grouped.putIfAbsent(gKey, () => []).add(entry);
    }

    for (final entries in grouped.values) {
      if (entries.length > maxRetainedDays) {
        entries.sort((a, b) => a.value.date.compareTo(b.value.date));
        final removeCount = entries.length - maxRetainedDays;
        for (var i = 0; i < removeCount; i++) {
          _snapshots.remove(entries[i].key);
        }
      }
    }
  }

  static bool hasSnapshot(String branch, String department, DateTime date) {
    pruneExpired();
    return _snapshots.containsKey(_buildKey(branch, department, date));
  }

  static ShiftBoardSnapshot? load(
    String branch,
    String department,
    DateTime date,
  ) {
    pruneExpired();
    return _snapshots[_buildKey(branch, department, date)];
  }

  static void save({
    required String branch,
    required String department,
    required DateTime date,
    required List<String> timeSlots,
    required Map<String, List<StaffTag>> board,
    required Map<StaffTag, String> leaveCoverNames,
    required int lunchCount,
    required int nightCount,
    required String headerSlotTime,
  }) {
    final copiedBoard = <String, List<StaffSnapshot>>{};
    for (final entry in board.entries) {
      copiedBoard[entry.key] = entry.value
          .map(
            (s) => StaffSnapshot(
              name: s.name,
              roles: List<String>.from(s.roles),
              colorValue: s.color.toARGB32(),
              coverName: leaveCoverNames[s],
            ),
          )
          .toList();
    }

    final normBranch = SavedBranchSession.normalizeBranch(branch);
    _snapshots[_buildKey(normBranch, department, date)] = ShiftBoardSnapshot(
      branch: normBranch,
      department: department,
      date: dateOnly(date),
      timeSlots: List<String>.from(timeSlots),
      board: copiedBoard,
      lunchCount: lunchCount,
      nightCount: nightCount,
      headerSlotTime: headerSlotTime,
      savedAt: DateTime.now(),
    );

    pruneExpired();
  }
}

class BranchRosterPreset {
  final List<String> timeSlots;
  final Map<String, List<StaffTag>> board;
  final List<String> preferredLeaveOrder;

  const BranchRosterPreset({
    required this.timeSlots,
    required this.board,
    required this.preferredLeaveOrder,
  });
}

class BranchRosterPresets {
  static BranchRosterPreset forBranch(String rawBranch) {
    return BranchRosterPreset(
      timeSlots: ['09:30', '10:30', '11:00', '12:00', '12:30', '13:00'],
      preferredLeaveOrder: [
        '李子瑄',
        '趙  燦',
        '張晏青',
        '鄧絜安',
        '白勝安',
        '吳傳民',
        '邱筠傑',
        '黃靖棱',
        '劉長恩',
        '曹雅婷',
        '陳美杏',
        '盧思雯',
        '羅玉晴',
        '邱鈺芝',
        '謝宗成',
        '楊沛玥',
        '羅家偉',
        '彭鳳珠',
        '林苡甄',
        '古耀文',
        '游振威',
        '林羿妏',
        '韋昌輝',
        '朱冠宇',
        '蔡珈欣',
        '陳宇湞',
        '吳佳璇',
        '孫千雯',
        '吳昌展',
        '鍾依璇',
        '章為凱',
        '鍾子葳',
      ],
      board: {
        'HEADER|一樓': [StaffTag(name: '李子瑄')],
        '09:30|一樓': [
          StaffTag(name: '羅玉晴', roles: ['櫃台']),
          StaffTag(name: '羅家偉', roles: ['菜口吧檯']),
          StaffTag(name: '古耀文', roles: ['小菜廚', '服儀檢查']),
        ],
        '09:30|二樓': [
          StaffTag(name: '彭鳳珠', roles: ['飯菜統籌']),
        ],
        '09:30|三樓': [StaffTag(name: '蔡珈欣')],
        '10:30|一樓': [
          StaffTag(name: '趙  燦', roles: ['領檯'], color: Color(0xFFFEE2E2)),
          StaffTag(name: '邱筠傑', roles: ['巡樓層'], color: Color(0xFFDBEAFE)),
          StaffTag(name: '陳美杏', roles: ['外帶'], color: Color(0xFFDCFCE7)),
        ],
        '10:30|二樓': [StaffTag(name: '曹雅婷', color: Color(0xFFFEE2E2))],
        '10:30|三樓': [StaffTag(name: '黃靖棱')],
        '11:00|一樓': [
          StaffTag(name: '張晏青'),
          StaffTag(name: '吳傳民'),
          StaffTag(name: '白勝安', roles: ['開班巡檢']),
        ],
        '11:00|二樓': [StaffTag(name: '劉長恩')],
        '11:00|三樓': [StaffTag(name: '盧思雯'), StaffTag(name: '林苡甄')],
        '12:00|一樓': [StaffTag(name: '朱冠宇'), StaffTag(name: '邱鈺芝')],
        '12:00|二樓': [StaffTag(name: '鍾子葳', color: Color(0xFFFEF3C7))],
        '12:00|三樓': [StaffTag(name: '吳昌展')],
        '12:30|一樓': [StaffTag(name: '韋昌輝')],
        '13:00|一樓': [StaffTag(name: '鄧絜安', color: Color(0xFFFFEDD5))],
        'LOGISTICS': [
          StaffTag(name: '孫千雯', roles: ['後勤支援']),
        ],
        'LEAVE': [
          StaffTag(name: '謝宗成', color: Color(0xFFE0E7FF)),
          StaffTag(name: '楊沛玥', color: Color(0xFFE0E7FF)),
          StaffTag(name: '游振威', color: Color(0xFFE0E7FF)),
          StaffTag(name: '林羿妏', color: Color(0xFFE0E7FF)),
          StaffTag(name: '陳宇湞', color: Color(0xFFE0E7FF)),
          StaffTag(name: '吳佳璇', color: Color(0xFFE0E7FF)),
          StaffTag(name: '鍾依璇', color: Color(0xFFE0E7FF)),
          StaffTag(name: '章為凱', color: Color(0xFFE0E7FF)),
        ],
      },
    );
  }
}

class LoginPreset {
  final String id;
  final String title;
  final String subtitle;
  final String badge;
  final int defaultLunch;
  final int defaultNight;
  final String defaultHeaderSlotTime;
  final IconData icon;
  final Color accentColor;

  const LoginPreset({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.defaultLunch,
    required this.defaultNight,
    required this.defaultHeaderSlotTime,
    required this.icon,
    required this.accentColor,
  });
}

String formatDateWithWeekday(DateTime date) {
  const weekdays = ['日', '一', '二', '三', '四', '五', '六'];
  final weekday = weekdays[date.weekday % 7];
  return '${date.month}/${date.day} ($weekday)';
}

class LoginGatePage extends StatefulWidget {
  const LoginGatePage({super.key});

  @override
  State<LoginGatePage> createState() => _LoginGatePageState();
}

class _LoginGatePageState extends State<LoginGatePage> {
  static const List<LoginPreset> presets = [
    LoginPreset(
      id: 'lunch',
      title: '午班開班',
      subtitle: '',
      badge: '午班',
      defaultLunch: 0,
      defaultNight: 0,
      defaultHeaderSlotTime: '06:30',
      icon: Icons.wb_sunny_outlined,
      accentColor: Color(0xFFD97706),
    ),
    LoginPreset(
      id: 'dinner',
      title: '晚班交接',
      subtitle: '',
      badge: '晚班',
      defaultLunch: 0,
      defaultNight: 0,
      defaultHeaderSlotTime: '',
      icon: Icons.nights_stay_outlined,
      accentColor: Color(0xFF4F46E5),
    ),
  ];

  final TextEditingController _pinController = TextEditingController();

  late String _selectedBranch;
  late String _selectedDepartment;
  late String _selectedOperator;
  late String _selectedPresetId;
  late DateTime _selectedDate;
  late bool _rememberBranch;
  bool _obscurePin = true;
  String? _pinError;

  DateTime _defaultDateForPreset(String presetId) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return presetId == 'dinner' ? today : today.add(const Duration(days: 1));
  }

  void _selectPreset(String presetId) {
    setState(() {
      _selectedPresetId = presetId;
      _selectedDate = _defaultDateForPreset(presetId);
    });
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    _rememberBranch = SavedBranchSession.rememberBranch;
    _selectedBranch = SavedBranchSession.normalizeBranch(
      _rememberBranch
          ? SavedBranchSession.branchName
          : SavedBranchSession.supportedBranches.first,
    );

    final savedDept = _rememberBranch
        ? SavedBranchSession.department
        : SavedBranchSession.departments.first;
    _selectedDepartment = SavedBranchSession.departments.contains(savedDept)
        ? savedDept
        : SavedBranchSession.departments.first;

    final supervisors = SavedBranchSession.supervisorsForBranch(
      _selectedBranch,
    );
    final savedOperator = _rememberBranch
        ? SavedBranchSession.operatorName
        : supervisors.first;
    _selectedOperator = supervisors.contains(savedOperator)
        ? savedOperator
        : supervisors.first;

    final savedPresetId = _rememberBranch
        ? SavedBranchSession.presetId
        : presets.first.id;
    _selectedPresetId = presets.any((p) => p.id == savedPresetId)
        ? savedPresetId
        : presets.first.id;
    _selectedDate = _defaultDateForPreset(_selectedPresetId);

    _syncPinForCurrentBranch(notify: false);
  }

  void _onBranchSelected(String branch) {
    final normalized = SavedBranchSession.normalizeBranch(branch);
    final supervisors = SavedBranchSession.supervisorsForBranch(normalized);
    setState(() {
      _selectedBranch = normalized;
      if (!supervisors.contains(_selectedOperator)) {
        _selectedOperator = supervisors.first;
      }
      _pinController.clear();
      _obscurePin = true;
      _pinError = null;
    });
  }

  void _syncPinForCurrentBranch({bool notify = true}) {
    _pinController.clear();
    _obscurePin = true;
    _pinError = null;
    if (notify && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      locale: const Locale('zh', 'TW'),
      initialDate: _selectedDate,
      firstDate: DateTime(_selectedDate.year - 2, 1, 1),
      lastDate: DateTime(_selectedDate.year + 2, 12, 31),
      helpText: '選擇班表日期',
      cancelText: '取消',
      confirmText: '確定',
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  void _enterBoard() {
    final branch = SavedBranchSession.normalizeBranch(_selectedBranch);
    final expectedPin = SavedBranchSession.pinForBranch(branch);
    final enteredPin = _pinController.text.trim();

    if (enteredPin != expectedPin) {
      setState(() {
        _pinError = 'PIN 碼錯誤，請重新輸入';
      });
      return;
    }

    final preset = presets.firstWhere(
      (p) => p.id == _selectedPresetId,
      orElse: () => presets.first,
    );
    final supervisors = SavedBranchSession.supervisorsForBranch(branch);
    final operatorName = supervisors.contains(_selectedOperator)
        ? _selectedOperator
        : supervisors.first;
    final isDinnerShift = preset.id == 'dinner';

    SavedBranchSession.rememberBranch = _rememberBranch;
    if (_rememberBranch) {
      SavedBranchSession.branchName = branch;
      SavedBranchSession.department = _selectedDepartment;
      SavedBranchSession.operatorName = operatorName;
      SavedBranchSession.presetId = preset.id;
      SavedBranchSession.selectedDate = _selectedDate;
      SavedBranchSession.markBranchVerified(branch);
    } else {
      SavedBranchSession.verifiedBranches.remove(branch);
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ShiftBoardPage(
          branchName: branch,
          department: _selectedDepartment,
          operatorName: '$operatorName（$_selectedDepartment）',
          initialDate: _selectedDate,
          initialDateLabel: formatDateWithWeekday(_selectedDate),
          initialLunchCount: 0,
          initialNightCount: 0,
          initialHeaderSlotTime: '',
          isDinnerShift: isDinnerShift,
        ),
      ),
    );
  }

  Widget _buildPresetCard(LoginPreset preset, {double? width}) {
    final selected = preset.id == _selectedPresetId;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _selectPreset(preset.id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFE0F2FE) : const Color(0xFFF8FAFC),
            border: Border.all(
              color: selected ? preset.accentColor : Colors.black26,
              width: selected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(preset.icon, size: 18, color: preset.accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (preset.badge.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: preset.accentColor,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              preset.badge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            preset.title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const double fieldHeight = 44;
    const sharedInputDecoration = InputDecoration(
      border: OutlineInputBorder(),
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );

    final branchSupervisors = SavedBranchSession.supervisorsForBranch(
      _selectedBranch,
    );
    final currentOperator = branchSupervisors.contains(_selectedOperator)
        ? _selectedOperator
        : branchSupervisors.first;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(2),
          child: Divider(height: 2, thickness: 2, color: Colors.black),
        ),
        title: const Text(
          '海樂軒排班白板V0.5',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 560;
          final bottomInset = MediaQuery.of(context).viewInsets.bottom;

          final branchField = SizedBox(
            height: fieldHeight,
            child: DropdownButtonFormField<String>(
              key: ValueKey('branch-$_selectedBranch'),
              initialValue: _selectedBranch,
              isExpanded: true,
              menuMaxHeight: 240,
              decoration: sharedInputDecoration.copyWith(labelText: '分店名稱'),
              items: SavedBranchSession.supportedBranches
                  .map(
                    (b) => DropdownMenuItem<String>(value: b, child: Text(b)),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) _onBranchSelected(value);
              },
            ),
          );

          final operatorField = SizedBox(
            height: fieldHeight,
            child: DropdownButtonFormField<String>(
              key: ValueKey('operator-$_selectedBranch-$currentOperator'),
              initialValue: currentOperator,
              isExpanded: true,
              menuMaxHeight: 240,
              decoration: sharedInputDecoration.copyWith(labelText: '主管名稱'),
              items: branchSupervisors
                  .map(
                    (name) => DropdownMenuItem<String>(
                      value: name,
                      child: Text(name),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedOperator = value);
                }
              },
            ),
          );

          final pinField = SizedBox(
            height: fieldHeight,
            child: TextField(
              controller: _pinController,
              obscureText: _obscurePin,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => _enterBoard(),
              onChanged: (_) {
                if (_pinError != null) {
                  setState(() => _pinError = null);
                }
              },
              decoration: sharedInputDecoration.copyWith(
                labelText: '請輸入PIN碼（預設 1234）',
                suffixIcon: IconButton(
                  tooltip: _obscurePin ? '顯示 PIN' : '隱藏 PIN',
                  onPressed: () => setState(() => _obscurePin = !_obscurePin),
                  icon: Icon(
                    _obscurePin ? Icons.visibility : Icons.visibility_off,
                    size: 18,
                  ),
                ),
              ),
            ),
          );

          final rememberCheckbox = SizedBox(
            height: fieldHeight,
            child: Material(
              type: MaterialType.transparency,
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.circular(6),
              child: CheckboxListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                visualDensity: VisualDensity.compact,
                title: const Text(
                  '記住分店設定',
                  style: TextStyle(fontSize: 12.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: _rememberBranch,
                onChanged: (v) {
                  final enabled = v ?? true;
                  setState(() {
                    _rememberBranch = enabled;
                    SavedBranchSession.rememberBranch = enabled;
                  });
                  _syncPinForCurrentBranch();
                },
              ),
            ),
          );

          final dateButton = OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month, size: 18),
            label: Text('班表日期：${formatDateWithWeekday(_selectedDate)}'),
          );

          final enterButton = FilledButton.icon(
            onPressed: _enterBoard,
            icon: const Icon(Icons.login, size: 18),
            label: const Text('開始排班'),
          );

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + bottomInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 28).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Container(
                    padding: EdgeInsets.all(isCompact ? 14 : 18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.black, width: 2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isCompact)
                          Row(
                            children: [
                              Expanded(child: _buildPresetCard(presets[0])),
                              const SizedBox(width: 8),
                              Expanded(child: _buildPresetCard(presets[1])),
                            ],
                          )
                        else
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: presets
                                .map((p) => _buildPresetCard(p, width: 220))
                                .toList(),
                          ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: SavedBranchSession.departments.map((dept) {
                            final selected = _selectedDepartment == dept;
                            return ChoiceChip(
                              label: Text(dept),
                              selected: selected,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                setState(() => _selectedDepartment = dept);
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        if (isCompact) ...[
                          branchField,
                          const SizedBox(height: 10),
                          operatorField,
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: pinField),
                              const SizedBox(width: 8),
                              Expanded(child: rememberCheckbox),
                            ],
                          ),
                        ] else ...[
                          Row(
                            children: [
                              Expanded(child: branchField),
                              const SizedBox(width: 12),
                              Expanded(child: operatorField),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: pinField),
                              const SizedBox(width: 12),
                              Expanded(child: rememberCheckbox),
                            ],
                          ),
                        ],
                        SizedBox(
                          height: 22,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _pinError == null
                                ? null
                                : Text(
                                    _pinError!,
                                    style: const TextStyle(
                                      color: Color(0xFFDC2626),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (isCompact) ...[
                          SizedBox(width: double.infinity, child: dateButton),
                          const SizedBox(height: 8),
                          SizedBox(width: double.infinity, child: enterButton),
                        ] else
                          Row(
                            children: [
                              Expanded(child: dateButton),
                              const SizedBox(width: 12),
                              enterButton,
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class StaffTag {
  final String name;
  List<String> roles;
  final Color color;

  StaffTag({
    required this.name,
    List<String>? roles,
    this.color = const Color(0xFFF3F4F6),
  }) : roles = roles ?? <String>[];
}

class DragPayload {
  final StaffTag staff;
  final String fromKey;

  const DragPayload({required this.staff, required this.fromKey});
}

Future<Object?> showLandscapeStaffInputDialog({
  required BuildContext context,
  required String title,
  required String fieldLabel,
  required String fieldHint,
  required String confirmLabel,
  List<Color>? palette,
  Color? initialColor,
  List<StaffTag> existingStaff = const [],
}) {
  return showDialog<Object>(
    context: context,
    useSafeArea: false,
    builder: (dialogContext) => _LandscapeStaffInputDialog(
      title: title,
      fieldLabel: fieldLabel,
      fieldHint: fieldHint,
      confirmLabel: confirmLabel,
      palette: palette,
      initialColor: initialColor,
      existingStaff: existingStaff,
    ),
  );
}

class _LandscapeStaffInputDialog extends StatefulWidget {
  final String title;
  final String fieldLabel;
  final String fieldHint;
  final String confirmLabel;
  final List<Color>? palette;
  final Color? initialColor;
  final List<StaffTag> existingStaff;

  const _LandscapeStaffInputDialog({
    required this.title,
    required this.fieldLabel,
    required this.fieldHint,
    required this.confirmLabel,
    this.palette,
    this.initialColor,
    this.existingStaff = const [],
  });

  @override
  State<_LandscapeStaffInputDialog> createState() =>
      _LandscapeStaffInputDialogState();
}

class _LandscapeStaffInputDialogState extends State<_LandscapeStaffInputDialog> {
  late final TextEditingController _nameController;
  late Color _selectedColor;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _selectedColor =
        widget.initialColor ??
        (widget.palette?.isNotEmpty == true
            ? widget.palette!.first
            : const Color(0xFFF3F4F6));
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submitText() {
    final text = _nameController.text.trim();
    if (text.isEmpty) return;
    if (widget.palette != null) {
      Navigator.pop(context, (name: text, color: _selectedColor));
    } else {
      Navigator.pop(context, text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    final topInset = media.padding.top;
    final availHeight = math.max(
      96.0,
      media.size.height - topInset - bottomInset - 12.0,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(14, topInset + 6, 14, bottomInset + 6),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 440, maxHeight: availHeight),
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            elevation: 6,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    fit: FlexFit.loose,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.zero,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _nameController,
                            autofocus: true,
                            style: const TextStyle(fontSize: 13),
                            onSubmitted: (_) => _submitText(),
                            decoration: InputDecoration(
                              labelText: widget.fieldLabel,
                              hintText: widget.fieldHint,
                              border: const OutlineInputBorder(),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                          ),
                          if (widget.palette != null) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  '顏色：',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.black54,
                                  ),
                                ),
                                ...widget.palette!.map((c) {
                                  final isSelected = c == _selectedColor;
                                  return InkWell(
                                    onTap: () =>
                                        setState(() => _selectedColor = c),
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: c,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isSelected
                                              ? Colors.black
                                              : Colors.black26,
                                          width: isSelected ? 2.5 : 1,
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ],
                          if (widget.existingStaff.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            const Text(
                              '或從現有人員選擇：',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.black54,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: widget.existingStaff.map((s) {
                                return ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 0,
                                  ),
                                  label: Text(
                                    s.name,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  onPressed: () => Navigator.pop(context, s),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 2,
                          ),
                        ),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 2,
                          ),
                        ),
                        onPressed: _submitText,
                        child: Text(widget.confirmLabel),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DigitWheel extends StatelessWidget {
  final FixedExtentScrollController controller;
  final ValueChanged<int> onChanged;
  final String label;

  const _DigitWheel({
    required this.controller,
    required this.onChanged,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.black54),
        ),
        SizedBox(
          width: 40,
          height: 84,
          child: CupertinoPicker(
            scrollController: controller,
            itemExtent: 26,
            useMagnifier: true,
            magnification: 1.08,
            onSelectedItemChanged: onChanged,
            children: List.generate(
              10,
              (d) => Center(
                child: Text(
                  '$d',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ShiftBoardPage extends StatefulWidget {
  final String branchName;
  final String department;
  final String operatorName;
  final DateTime initialDate;
  final String initialDateLabel;
  final int initialLunchCount;
  final int initialNightCount;
  final String initialHeaderSlotTime;
  final bool isDinnerShift;
  final GallerySaveCallback? onSaveToGallery;

  const ShiftBoardPage({
    super.key,
    this.branchName = '菜園旗艦店',
    this.department = '外場',
    this.operatorName = '值班主管',
    required this.initialDate,
    this.initialDateLabel = '12/19 (六)',
    this.initialLunchCount = 0,
    this.initialNightCount = 0,
    this.initialHeaderSlotTime = '',
    this.isDinnerShift = false,
    this.onSaveToGallery,
  });

  @override
  State<ShiftBoardPage> createState() => _ShiftBoardPageState();
}

class _ShiftBoardPageState extends State<ShiftBoardPage> {
  static const Set<String> firstFloorOnlyRoles = {
    '櫃台',
    '菜口吧檯',
    '領檯',
    '小菜廚',
    '小菜櫥',
    '外帶',
  };

  static const List<String> _logisticsPriorityNames = ['陳宇湞', '吳佳璇', '孫千雯'];

  static const List<String> commonTimePresets = [
    '06:30',
    '07:30',
    '09:30',
    '10:00',
    '10:30',
    '11:00',
    '11:30',
    '12:00',
    '12:30',
    '13:00',
    '13:30',
    '17:00',
    '17:30',
    '18:00',
  ];

  static const List<Color> _magnetPalette = [
    Color(0xFFF3F4F6),
    Color(0xFFFEE2E2),
    Color(0xFFDBEAFE),
    Color(0xFFDCFCE7),
    Color(0xFFFEF3C7),
    Color(0xFFFFEDD5),
    Color(0xFFE0E7FF),
  ];

  static const List<double> _baseColumnWeights = [
    1.15, // 時間
    4.6, // 一樓
    2.25, // 二樓
    2.2, // 三樓
    1.45, // 後勤
    1.85, // 休假（基準）
  ];

  static const double _logicalBoardWidth = 760.0;
  static const double _headerSlotTimeFontSize = 10.5;
  static const double _defaultNameFontSize = 14.5;
  static const double _timeMagnetFontSize = 12.0;

  final List<String> timeSlots = ['09:30'];
  List<String> preferredLeaveOrder = const [];

  final List<String> zones = ['一樓', '二樓', '三樓'];
  final List<String> quickRoles = [
    '樓主',
    '櫃台',
    '菜口吧檯',
    '小菜廚',
    '服儀檢查',
    '飯菜統籌',
    '領檯',
    '巡樓層',
    '外帶',
    '開班巡檢',
  ];

  final Map<String, List<StaffTag>> board = {};
  final Map<StaffTag, String> leaveCoverNames = {};
  final ScrollController _verticalScrollController = ScrollController();
  final GlobalKey _boardCaptureKey = GlobalKey();

  ScheduleStatus _scheduleStatus = ScheduleStatus.unscheduled;
  bool _leaveExpanded = false;
  bool _isCapturingBoard = false;

  Timer? _autoScrollTimer;
  double _autoScrollVelocity = 0;

  late DateTime currentDate;
  late String dateLabel;
  late int lunchCount;
  late int nightCount;
  late String headerSlotTime;

  double _lastEffectiveLogicalWidth = _logicalBoardWidth;
  double _lastLogicalTotalHeight = 520.0;
  double _lastBodyHeight = 360.0;
  int _lastLeaveColumns = 2;
  double _lastNameScale = 1.2;
  List<double> _lastColWidths = const [90, 260, 120, 110, 80, 130];
  List<double> _lastRowHeights = const [90];

  static const double _headerHeight = 46;
  static const double _rowMinHeight = 84;
  static const Color _lineColor = Colors.black;
  static const double _thickLine = 2.0;
  static const double _thinLine = 1.0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _initData();
  }

  @override
  void dispose() {
    _stopAutoScroll();
    _verticalScrollController.dispose();
    super.dispose();
  }

  double _chipHeight(StaffTag s, String cellKey) {
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';
    final roleCount = isNarrowSide ? 0 : math.min(4, s.roles.length);
    final cover = isLeave ? leaveCoverNames[s] : null;
    final hasCover = cover != null && cover.isNotEmpty;
    final hasViolation =
        !_isFirstFloorCell(cellKey) && s.roles.any(_isFirstFloorOnlyRole);
    return roleCount * 19.0 +
        28.0 +
        (hasCover ? 18.0 : 0.0) +
        (hasViolation ? 4.0 : 0.0) +
        6.0;
  }

  double _estimateRowHeight(String timeSlot, List<double> colWidths) {
    double maxHeight = _rowMinHeight;
    for (var zIdx = 0; zIdx < zones.length; zIdx++) {
      final zone = zones[zIdx];
      final key = '$timeSlot|$zone';
      final list = board[key] ?? const <StaffTag>[];
      if (list.isEmpty) continue;

      final colW = colWidths[zIdx + 1];
      final availW = math.max(82.0, colW - 12.0);
      double curX = 0;
      double curRowMaxH = 0;
      double totalH = 12.0;

      for (final s in list) {
        final chipW = _computeChipWidth(s, key);
        final h = _chipHeight(s, key);
        if (curX > 0 && curX + chipW > availW) {
          totalH += curRowMaxH + 6.0;
          curX = chipW + 4.0;
          curRowMaxH = h;
        } else {
          curX += chipW + 4.0;
          curRowMaxH = math.max(curRowMaxH, h);
        }
      }
      totalH += curRowMaxH;
      maxHeight = math.max(maxHeight, totalH);
    }
    return maxHeight;
  }

  double _computeChipWidth(StaffTag s, String cellKey) {
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';
    const double chipMinWidth = 78;
    final EdgeInsets namePadding = isNarrowSide
        ? const EdgeInsets.symmetric(horizontal: 5, vertical: 3)
        : const EdgeInsets.symmetric(horizontal: 6, vertical: 4);
    final isLee = s.name.trim() == '李子瑄';
    final double nameFontSize = (!isLeave && isLee)
        ? _headerSlotTimeFontSize
        : _defaultNameFontSize;

    final textPainter = TextPainter(
      text: TextSpan(
        text: s.name,
        style: TextStyle(fontSize: nameFontSize, fontWeight: FontWeight.bold),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    return math
        .max(chipMinWidth, textPainter.width + namePadding.horizontal + 16.0)
        .ceil()
        .toDouble();
  }

  int _logisticsOrderIndex(String rawName) {
    final norm = _normalizeName(rawName);
    final idx = _logisticsPriorityNames
        .map(_normalizeName)
        .toList()
        .indexOf(norm);
    return idx == -1 ? 999 : idx;
  }

  int _leaveOrderIndex(String rawName) {
    final norm = _normalizeName(rawName);
    final logIdx = _logisticsOrderIndex(rawName);
    if (logIdx != 999) return logIdx;
    if (norm == _normalizeName('李子瑄')) return 3;
    final prefIdx = preferredLeaveOrder
        .map(_normalizeName)
        .toList()
        .indexOf(norm);
    return prefIdx == -1 ? 999 : 10 + prefIdx;
  }

  void _sortLeaveList(List<StaffTag> list) {
    final originalIndex = <StaffTag, int>{
      for (var i = 0; i < list.length; i++) list[i]: i,
    };
    list.sort((a, b) {
      final rankA = _leaveOrderIndex(a.name);
      final rankB = _leaveOrderIndex(b.name);
      if (rankA != rankB) return rankA.compareTo(rankB);
      return originalIndex[a]!.compareTo(originalIndex[b]!);
    });
  }

  List<String> _sortRoles(Iterable<String> roles) {
    final indexed = roles.toList().asMap().entries.toList();
    indexed.sort((a, b) {
      final ra = a.value.trim();
      final rb = b.value.trim();
      int priority(String r) {
        if (r == '樓主') return 0;
        if (r == '領檯') return 1;
        return 2;
      }

      final pa = priority(ra);
      final pb = priority(rb);
      if (pa != pb) return pa.compareTo(pb);
      if (pa < 2) return a.key.compareTo(b.key);

      final lenDiff = ra.runes.length.compareTo(rb.runes.length);
      if (lenDiff != 0) return lenDiff;
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  TimeOfDay? _parseTimeOfDay(String raw) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(trimmed);
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  String _formatTimeOfDay(TimeOfDay time) {
    final h = time.hour.toString().padLeft(2, '0');
    final m = time.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String? _normalizeTimeInput(String raw) {
    final parsed = _parseTimeOfDay(raw);
    if (parsed == null) return null;
    return _formatTimeOfDay(parsed);
  }

  String? _validateSlotTime(
    String raw, {
    Set<String> existingSlots = const {},
    String? ignoreSlot,
  }) {
    final normalized = _normalizeTimeInput(raw);
    if (normalized == null) {
      return '格式錯誤，請使用 HH:mm（例如 09:30）';
    }
    final normalizedIgnore = ignoreSlot == null
        ? null
        : _normalizeTimeInput(ignoreSlot);
    final existingNormalized = existingSlots
        .map((e) => _normalizeTimeInput(e) ?? e.trim())
        .toSet();
    if (normalized != normalizedIgnore &&
        existingNormalized.contains(normalized)) {
      return '時段 $normalized 已存在，請勿重複';
    }
    return null;
  }

  Widget _buildTimePickerControls({
    required BuildContext dialogContext,
    required String currentValue,
    required ValueChanged<String> onChanged,
    String? errorText,
    List<String> extraPresets = const [],
  }) {
    final normalizedCurrent = _normalizeTimeInput(currentValue);
    final dropdownOptions = <String>{
      ...commonTimePresets,
      ...extraPresets,
      if (normalizedCurrent != null) normalizedCurrent,
    }.toList()..sort();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final initial =
                      _parseTimeOfDay(currentValue) ??
                      const TimeOfDay(hour: 9, minute: 30);
                  final picked = await showTimePicker(
                    context: dialogContext,
                    initialTime: initial,
                    helpText: '選擇時間',
                    cancelText: '取消',
                    confirmText: '確定',
                  );
                  if (picked != null) {
                    onChanged(_formatTimeOfDay(picked));
                  }
                },
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(
                  normalizedCurrent == null
                      ? 'TimePicker 選時間'
                      : 'TimePicker：$normalizedCurrent',
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('preset-${normalizedCurrent ?? 'none'}'),
                initialValue: normalizedCurrent,
                isExpanded: true,
                menuMaxHeight: 240,
                decoration: const InputDecoration(
                  labelText: '常用時段',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                items: dropdownOptions
                    .map(
                      (t) => DropdownMenuItem<String>(
                        value: t,
                        child: Text(t, style: const TextStyle(fontSize: 13)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              ),
            ),
          ],
        ),
        if (errorText != null) ...[
          const SizedBox(height: 6),
          Text(
            errorText,
            style: const TextStyle(
              color: Color(0xFFDC2626),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  int _computeLeaveColumns(
    int leaveCount, {
    required bool isLandscape,
    double availWidth = double.infinity,
    int maxColumns = 2,
  }) {
    if (leaveCount <= 3) return 1;
    final effectiveMax = maxColumns.clamp(1, 2);
    if (!isLandscape && availWidth < 460) return 1;
    return effectiveMax;
  }

  double _computeLeaveWeight(int leaveColumns) {
    return leaveColumns <= 1 ? 1.85 : 2.75;
  }

  List<double> _computeColumnWidths(
    double innerBoardWidth, {
    required int leaveColumns,
  }) {
    final weights = List<double>.from(_baseColumnWeights);
    weights[5] = _computeLeaveWeight(leaveColumns);
    final totalWeight = weights.reduce((a, b) => a + b);
    return weights.map((w) => innerBoardWidth * (w / totalWeight)).toList();
  }

  void _saveCurrentDay({ScheduleStatus? nextStatus}) {
    ShiftBoardStorage.save(
      branch: widget.branchName,
      department: widget.department,
      date: currentDate,
      timeSlots: timeSlots,
      board: board,
      leaveCoverNames: leaveCoverNames,
      lunchCount: lunchCount,
      nightCount: nightCount,
      headerSlotTime: headerSlotTime,
    );
    if (nextStatus != null) {
      _scheduleStatus = nextStatus;
    } else if (_scheduleStatus == ScheduleStatus.unscheduled) {
      _scheduleStatus = ScheduleStatus.scheduling;
    }
  }

  void _loadPresetBase() {
    leaveCoverNames.clear();
    final preset = BranchRosterPresets.forBranch(widget.branchName);
    preferredLeaveOrder = preset.preferredLeaveOrder;
    timeSlots
      ..clear()
      ..addAll(preset.timeSlots);

    board.clear();
    for (final entry in preset.board.entries) {
      board[entry.key] = entry.value
          .map(
            (s) => StaffTag(
              name: s.name,
              roles: _sortRoles(s.roles),
              color: s.color,
            ),
          )
          .toList();
    }
  }

  void _loadOrInitForDate(DateTime nextDate, {bool isInitialLoad = false}) {
    currentDate = ShiftBoardStorage.dateOnly(nextDate);
    dateLabel = formatDateWithWeekday(currentDate);
    SavedBranchSession.selectedDate = currentDate;
    _leaveExpanded = false;

    leaveCoverNames.clear();
    _loadPresetBase();
    lunchCount = 0;
    nightCount = 0;
    headerSlotTime = '';
    _resetAllToLeave();
    if (widget.isDinnerShift) {
      headerSlotTime = '';
      board['HEADER|一樓'] = <StaffTag>[];
    }
    _scheduleStatus = ScheduleStatus.unscheduled;
  }

  String _normalizeName(String raw) =>
      raw.replaceAll(RegExp(r'[\s\u3000]+'), '').trim();

  bool _isHostRole(String role) => role.trim() == '樓主';
  bool _isLeadRole(String role) => role.trim() == '領檯';
  bool _isFirstFloorOnlyRole(String role) =>
      firstFloorOnlyRoles.contains(role.trim());
  bool _isFirstFloorCell(String cellKey) =>
      cellKey == 'HEADER|一樓' || cellKey.endsWith('|一樓');

  String _cellLabel(String cellKey) {
    if (cellKey == 'HEADER|一樓') return '一樓表頭槽';
    if (cellKey == 'LOGISTICS') return '後勤區';
    if (cellKey == 'LEAVE') return '休假區';
    return cellKey.replaceAll('|', ' ');
  }

  List<String> _restrictedRolesIn(Iterable<String> roles) =>
      roles.where(_isFirstFloorOnlyRole).toList();

  Color _roleBgColor(String role) {
    if (_isHostRole(role)) return const Color(0xFFDC2626);
    if (_isLeadRole(role)) return const Color(0xFF2563EB);
    return const Color(0xFFFEF9C3);
  }

  Color _roleBorderColor(String role) {
    if (_isHostRole(role)) return const Color(0xFF991B1B);
    if (_isLeadRole(role)) return const Color(0xFF1D4ED8);
    return const Color(0xFFCA8A04);
  }

  Color _roleTextColor(String role) {
    if (_isHostRole(role) || _isLeadRole(role)) return Colors.white;
    return Colors.black87;
  }

  List<StaffTag> _existingHostsInCell(String cellKey, {StaffTag? exclude}) {
    final list = board[cellKey] ?? const <StaffTag>[];
    return list
        .where(
          (s) =>
              (exclude == null || !identical(s, exclude)) &&
              s.roles.any(_isHostRole),
        )
        .toList();
  }

  void _clearHostRoleFromCell(String cellKey, {StaffTag? exclude}) {
    final list = board[cellKey];
    if (list == null) return;
    for (final s in list) {
      if (exclude != null && identical(s, exclude)) continue;
      s.roles.removeWhere(_isHostRole);
    }
  }

  Future<String?> _confirmFirstFloorOnlyRolesDialog({
    required String staffName,
    required String targetKey,
    required List<String> restrictedRoles,
    required String contextDesc,
  }) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('一樓限定崗位提醒'),
        content: SingleChildScrollView(
          child: Text(
            '$staffName 的「${restrictedRoles.join('、')}」只能在一樓區域，目前目標為「${_cellLabel(targetKey)}」（$contextDesc）。是否仍要保留？',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'CANCEL'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'STRIP'),
            child: const Text('移除限定崗位'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
            ),
            onPressed: () => Navigator.pop(dialogContext, 'KEEP'),
            child: const Text('仍要保留'),
          ),
        ],
      ),
    );
  }

  void _updateAutoScroll(Offset globalPosition) {
    if (!_verticalScrollController.hasClients) {
      _stopAutoScroll();
      return;
    }
    final pos = _verticalScrollController.position;
    if (pos.maxScrollExtent <= 0.5) {
      _stopAutoScroll();
      return;
    }

    final media = MediaQuery.of(context);
    const double edgeZone = 72;
    final double topThreshold = media.padding.top + kToolbarHeight + edgeZone;
    final double bottomThreshold =
        media.size.height - media.padding.bottom - edgeZone;

    double nextVelocity = 0;
    if (globalPosition.dy < topThreshold) {
      final ratio = ((topThreshold - globalPosition.dy) / edgeZone).clamp(
        0.15,
        1.0,
      );
      nextVelocity = -14 * ratio;
    } else if (globalPosition.dy > bottomThreshold) {
      final ratio = ((globalPosition.dy - bottomThreshold) / edgeZone).clamp(
        0.15,
        1.0,
      );
      nextVelocity = 14 * ratio;
    }

    _autoScrollVelocity = nextVelocity;
    if (_autoScrollVelocity == 0) {
      _stopAutoScroll();
      return;
    }

    _autoScrollTimer ??= Timer.periodic(const Duration(milliseconds: 24), (_) {
      if (!_verticalScrollController.hasClients || _autoScrollVelocity == 0) {
        return;
      }
      final currentPos = _verticalScrollController.position;
      final target =
          (_verticalScrollController.offset + _autoScrollVelocity * 0.6).clamp(
            currentPos.minScrollExtent,
            currentPos.maxScrollExtent,
          );
      if ((target - _verticalScrollController.offset).abs() >= 1.5) {
        _verticalScrollController.jumpTo(target);
      }
    });
  }

  void _stopAutoScroll() {
    _autoScrollVelocity = 0;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  void _initData() {
    _loadOrInitForDate(widget.initialDate, isInitialLoad: true);
  }

  ({
    String headerTime,
    String? headerStaffName,
    List<String> slots,
    Set<String> excludedNames,
  })
  _resetRuleForWeekday(int weekday, {bool isDinnerShift = false}) {
    if (isDinnerShift) {
      return (
        headerTime: '',
        headerStaffName: null,
        slots: const ['16:30', '17:00', '18:00'],
        excludedNames: const {'李子瑄', '吳佳璇', '孫千雯', '陳宇湞'},
      );
    }

    switch (weekday) {
      case DateTime.tuesday:
        return (
          headerTime: '07:30',
          headerStaffName: '勝宇',
          slots: const ['09:30', '10:00', '11:00'],
          excludedNames: {'吳佳璇', '孫千雯', '陳宇湞'},
        );
      case DateTime.saturday:
      case DateTime.sunday:
        return (
          headerTime: '06:30',
          headerStaffName: null,
          slots: const ['09:30', '10:30', '11:00'],
          excludedNames: {'李子瑄'},
        );
      case DateTime.monday:
      case DateTime.wednesday:
      case DateTime.thursday:
      case DateTime.friday:
      default:
        return (
          headerTime: '06:30',
          headerStaffName: null,
          slots: const ['10:00', '11:00'],
          excludedNames: {'李子瑄', '吳佳璇', '孫千雯', '陳宇湞'},
        );
    }
  }

  void _resetAllToLeave() {
    final rule = _resetRuleForWeekday(
      currentDate.weekday,
      isDinnerShift: widget.isDinnerShift,
    );
    final excludedNormalized = rule.excludedNames.map(_normalizeName).toSet();

    final collected = <StaffTag>[];
    final logisticsCollected = <StaffTag>[];
    final keptEntries = <({String key, StaffTag staff})>[];
    StaffTag? matchedHeaderStaff;

    for (final entry in board.entries) {
      final key = entry.key;
      for (final staff in entry.value) {
        final isDuplicate =
            collected.any((existing) => identical(existing, staff)) ||
            logisticsCollected.any((existing) => identical(existing, staff)) ||
            keptEntries.any((existing) => identical(existing.staff, staff));
        if (isDuplicate) continue;

        final normName = _normalizeName(staff.name);
        final headerName = rule.headerStaffName;
        if (headerName != null &&
            matchedHeaderStaff == null &&
            normName == _normalizeName(headerName)) {
          staff.roles.clear();
          leaveCoverNames.remove(staff);
          matchedHeaderStaff = staff;
          continue;
        }

        if (_logisticsOrderIndex(staff.name) != 999) {
          staff.roles.clear();
          leaveCoverNames.remove(staff);
          logisticsCollected.add(staff);
        } else if (excludedNormalized.contains(normName)) {
          keptEntries.add((key: key, staff: staff));
        } else {
          staff.roles.clear();
          leaveCoverNames.remove(staff);
          collected.add(staff);
        }
      }
    }

    _sortLeaveList(collected);

    logisticsCollected.sort(
      (a, b) =>
          _logisticsOrderIndex(a.name).compareTo(_logisticsOrderIndex(b.name)),
    );

    headerSlotTime = rule.headerTime;
    timeSlots
      ..clear()
      ..addAll(rule.slots);

    final validSlotKeys = <String>{
      'HEADER|一樓',
      'LOGISTICS',
      'LEAVE',
      for (final t in timeSlots)
        for (final z in zones) '$t|$z',
    };

    board.clear();
    for (final key in validSlotKeys) {
      board[key] = <StaffTag>[];
    }

    final headerStaffName = rule.headerStaffName;
    if (headerStaffName != null && headerStaffName.isNotEmpty) {
      board['HEADER|一樓'] = [
        matchedHeaderStaff ?? StaffTag(name: headerStaffName),
      ];
    }

    final fallbackSlotKey = '${timeSlots.first}|一樓';
    for (final kept in keptEntries) {
      final targetKey = validSlotKeys.contains(kept.key)
          ? kept.key
          : fallbackSlotKey;
      if (targetKey == 'HEADER|一樓') {
        board['HEADER|一樓'] = [kept.staff];
      } else {
        board[targetKey]!.add(kept.staff);
      }
    }

    if (widget.isDinnerShift) {
      headerSlotTime = '';
      board['HEADER|一樓'] = <StaffTag>[];
    }

    board['LOGISTICS'] = logisticsCollected;
    board['LEAVE'] = collected;
  }

  Future<void> _confirmResetToLeave() async {
    final rule = _resetRuleForWeekday(
      currentDate.weekday,
      isDinnerShift: widget.isDinnerShift,
    );
    final headerTimeText = rule.headerTime.isEmpty ? '無' : rule.headerTime;
    final headerStaffText = widget.isDinnerShift
        ? '無'
        : (rule.headerStaffName ?? '依保留人員原位');
    final excludedText = rule.excludedNames.isEmpty
        ? '無（全部移至休假區）'
        : '保留 ${rule.excludedNames.join('、')}';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('確認重設班表？'),
        content: Text(
          '日期：$dateLabel\n'
          '• 表頭時間：$headerTimeText\n'
          '• 表頭人員：$headerStaffText\n'
          '• 後勤區：陳宇湞、吳佳璇、孫千雯\n'
          '• 休假區：$excludedText\n'
          '• 其餘人員清除崗位與代班名稱\n'
          '• 左側時間改為：${rule.slots.join('、')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('確認重設'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        lunchCount = 0;
        nightCount = 0;
        _leaveExpanded = false;
        _resetAllToLeave();
        _saveCurrentDay(nextStatus: ScheduleStatus.unscheduled);
      });
    }
  }

  void _backToLogin() {
    _saveCurrentDay(nextStatus: _scheduleStatus);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const LoginGatePage()),
    );
  }

  Future<bool> _confirmUpdateScheduledBoard(
    StaffTag staff,
    String targetKey,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('更新已排班表？'),
        content: Text(
          '目前班表為「已排班」，是否要將「${staff.name}」移至「${_cellLabel(targetKey)}」並退回「排班中」？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('更新排班表'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _confirmScheduledAndCapture() async {
    final finalized = await _captureBoardScreenshot();
    if (!mounted) return;

    setState(() {
      _saveCurrentDay(
        nextStatus: finalized
            ? ScheduleStatus.scheduled
            : ScheduleStatus.scheduling,
      );
    });
  }

  double _resolveCapturePixelRatio(double totalLogicalHeight) {
    if (totalLogicalHeight > 3200) return 1.0;
    if (totalLogicalHeight > 2200) return 1.25;
    return 1.5;
  }

  String _buildScreenshotFileName() {
    final y = currentDate.year.toString().padLeft(4, '0');
    final m = currentDate.month.toString().padLeft(2, '0');
    final d = currentDate.day.toString().padLeft(2, '0');
    return 'shift_$y$m${d}_${widget.department}';
  }

  Widget _buildFullPrintableBoard() {
    final colWidths = _lastColWidths;
    final rowHeights = _lastRowHeights;
    final bodyHeight = _lastBodyHeight;
    final leaveColumns = _lastLeaveColumns;
    final nameScale = _lastNameScale;
    final leftTableWidth =
        colWidths[0] + colWidths[1] + colWidths[2] + colWidths[3];
    final boardInnerWidth = leftTableWidth + colWidths[4] + colWidths[5];
    final exportWidth = boardInnerWidth + _thickLine * 2 + 8;

    return ClipRect(
      child: Container(
        width: exportWidth,
        color: Colors.white,
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  bottom: BorderSide(color: _lineColor, width: _thickLine),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    dateLabel,
                    style: const TextStyle(
                      color: Color(0xFF0284C7),
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      border: Border.all(
                        color: const Color(0xFF16A34A),
                        width: 0.9,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      '已排班',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        '中午：$lunchCount  晚上：$nightCount',
                        style: const TextStyle(
                          color: Color(0xFF0284C7),
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      '${widget.branchName} · ${widget.operatorName}',
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: boardInnerWidth + _thickLine * 2,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: _lineColor, width: _thickLine),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: boardInnerWidth,
                    height: _headerHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _headerCell('時間', width: colWidths[0]),
                        _floorHeaderWithSlot(
                          width: colWidths[1],
                          nameScale: nameScale,
                        ),
                        _headerCell('二樓', width: colWidths[2]),
                        _headerCell('三樓', width: colWidths[3]),
                        _headerCell('後勤', width: colWidths[4]),
                        _headerCell(
                          '休假',
                          width: colWidths[5],
                          showRightBorder: false,
                        ),
                      ],
                    ),
                  ),
                  const Divider(
                    height: _thickLine,
                    thickness: _thickLine,
                    color: _lineColor,
                  ),
                  SizedBox(
                    width: boardInnerWidth,
                    height: bodyHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: leftTableWidth,
                          child: Table(
                            border: const TableBorder(
                              verticalInside: BorderSide(
                                color: _lineColor,
                                width: _thickLine,
                              ),
                              horizontalInside: BorderSide(
                                color: _lineColor,
                                width: _thinLine,
                              ),
                            ),
                            columnWidths: {
                              0: FixedColumnWidth(colWidths[0]),
                              1: FixedColumnWidth(colWidths[1]),
                              2: FixedColumnWidth(colWidths[2]),
                              3: FixedColumnWidth(colWidths[3]),
                            },
                            children: List.generate(timeSlots.length, (idx) {
                              final t = timeSlots[idx];
                              final rowH = idx < rowHeights.length
                                  ? rowHeights[idx]
                                  : _rowMinHeight;
                              return TableRow(
                                children: [
                                  Container(
                                    constraints: BoxConstraints(minHeight: rowH),
                                    color: const Color(0xFFF8FAFC),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                      horizontal: 3,
                                    ),
                                    child: Center(child: _timeMagnet(idx, t)),
                                  ),
                                  ...zones.asMap().entries.map(
                                    (e) => TableCell(
                                      verticalAlignment:
                                          TableCellVerticalAlignment.fill,
                                      child: _tableCell(
                                        '$t|${e.value}',
                                        rowSpanHeight: rowH,
                                        columnWidth: colWidths[e.key + 1],
                                        nameScale: nameScale,
                                        leaveColumns: leaveColumns,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }),
                          ),
                        ),
                        Container(
                          width: colWidths[4],
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            border: Border(
                              left: BorderSide(
                                color: _lineColor,
                                width: _thickLine,
                              ),
                              right: BorderSide(
                                color: _lineColor,
                                width: _thickLine,
                              ),
                              bottom: BorderSide(
                                color: _lineColor,
                                width: _thickLine,
                              ),
                            ),
                          ),
                          child: _tableCell(
                            'LOGISTICS',
                            rowSpanHeight: bodyHeight,
                            columnWidth: colWidths[4],
                            nameScale: nameScale,
                            leaveColumns: leaveColumns,
                          ),
                        ),
                        Container(
                          width: colWidths[5],
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            border: Border(
                              bottom: BorderSide(
                                color: _lineColor,
                                width: _thickLine,
                              ),
                            ),
                          ),
                          child: _tableCell(
                            'LEAVE',
                            rowSpanHeight: bodyHeight,
                            columnWidth: colWidths[5],
                            nameScale: nameScale,
                            leaveColumns: leaveColumns,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<Uint8List?> _captureOffscreenBoardPngBytes({
    required double pixelRatio,
  }) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;

    final offscreenKey = GlobalKey();
    final completer = Completer<Uint8List?>();
    late OverlayEntry entry;

    entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -10000,
        top: -10000,
        child: SizedBox(
          width: _lastEffectiveLogicalWidth + 48,
          child: Material(
            color: Colors.white,
            child: RepaintBoundary(
              key: offscreenKey,
              child: _buildFullPrintableBoard(),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 32));
      final boundary =
          offscreenKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        completer.complete(null);
      } else {
        final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
        try {
          final ByteData? data = await image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          completer.complete(data?.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      }
    } catch (_) {
      completer.complete(null);
    } finally {
      entry.remove();
    }

    return completer.future;
  }

  Future<Uint8List?> _captureSingleBoundaryPngBytes({
    required double pixelRatio,
  }) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;

    final renderObject = _boardCaptureKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return null;

    if (renderObject.debugNeedsPaint) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!mounted) return null;
    }

    final latestBoundary = _boardCaptureKey.currentContext?.findRenderObject();
    if (latestBoundary is! RenderRepaintBoundary) return null;

    final ui.Image image = await latestBoundary.toImage(pixelRatio: pixelRatio);
    try {
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<Uint8List?> _captureBoardPngBytes({required double pixelRatio}) async {
    final offscreen = await _captureOffscreenBoardPngBytes(
      pixelRatio: pixelRatio,
    );
    if (offscreen != null && offscreen.isNotEmpty) {
      return offscreen;
    }
    return _captureSingleBoundaryPngBytes(pixelRatio: pixelRatio);
  }

  Future<void> _showGalleryPermissionGuideDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('需要相簿權限'),
        content: const Text(
          '請至 Android 設定 → 應用程式 → 權限，允許相簿／儲存空間存取，才能將班表截圖存入相簿。',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<PngSaveResult> _savePngBytes(Uint8List pngBytes) async {
    if (pngBytes.isEmpty) {
      return const PngSaveResult.failed('截圖資料為空');
    }

    final fileName = _buildScreenshotFileName();
    final customSaver = widget.onSaveToGallery;
    if (customSaver != null) {
      return customSaver(pngBytes, fileName);
    }

    try {
      final hasAccess = await Gal.hasAccess(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestAccess(toAlbum: true);
        if (!granted) {
          return const PngSaveResult.permissionDenied();
        }
      }

      await Gal.putImageBytes(pngBytes, name: fileName, album: '海樂軒排班表');
      return PngSaveResult.saved('相簿 / 海樂軒排班表 / $fileName.png');
    } on GalException catch (e) {
      if (e.type == GalExceptionType.accessDenied) {
        return const PngSaveResult.permissionDenied();
      }
      return PngSaveResult.failed(e.type.message);
    } catch (e) {
      return PngSaveResult.failed('$e');
    }
  }

  Future<bool> _sharePngToLine(Uint8List pngBytes) async {
    try {
      final fileName = _buildScreenshotFileName();
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName.png');
      await file.writeAsBytes(pngBytes, flush: true);

      final shareResult = await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text:
            '$dateLabel ${widget.branchName}${widget.department}排班表（中午：$lunchCount／晚上：$nightCount）',
      );
      return shareResult.status == ShareResultStatus.success ||
          shareResult.status == ShareResultStatus.unavailable;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('分享失敗：$e')));
      return false;
    }
  }

  Future<String?> _showPngPreviewDialog(Uint8List pngBytes) async {
    if (!mounted) return null;

    final fileName = _buildScreenshotFileName();
    final sizeKb = (pngBytes.length / 1024).toStringAsFixed(1);

    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('班表截圖預覽（$fileName.png）'),
        content: SizedBox(
          width: 460,
          child: LayoutBuilder(
            builder: (innerContext, constraints) {
              final maxDialogHeight = constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : MediaQuery.sizeOf(innerContext).height * 0.65;
              final previewHeight = (maxDialogHeight - 44).clamp(96.0, 420.0);

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '日期：$dateLabel · 大小：$sizeKb KB（可雙指縮放檢查）',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: previewHeight,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          border: Border.all(color: Colors.black26),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: InteractiveViewer(
                            minScale: 0.8,
                            maxScale: 3.5,
                            child: Image.memory(
                              pngBytes,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'CANCEL'),
            child: const Text('取消'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await _sharePngToLine(pngBytes);
              if (!dialogContext.mounted) return;
              if (ok) {
                Navigator.pop(dialogContext, 'SHARED');
              }
            },
            icon: const Icon(Icons.share, size: 18),
            label: const Text('分享至 LINE'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, 'SAVE'),
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('存入相簿'),
          ),
        ],
      ),
    );
  }

  Future<bool> _captureBoardScreenshot() async {
    if (_isCapturingBoard) return false;
    _isCapturingBoard = true;

    bool dialogOpened = false;
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(context);
    final rootContext = context;

    try {
      if (mounted) {
        dialogOpened = true;
        showDialog<void>(
          context: rootContext,
          barrierDismissible: false,
          builder: (_) => const PopScope(
            canPop: false,
            child: AlertDialog(
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  SizedBox(width: 14),
                  Text('正在產生班表截圖…'),
                ],
              ),
            ),
          ),
        );
      }

      final pixelRatio = _resolveCapturePixelRatio(_lastLogicalTotalHeight);
      final pngBytes = await _captureBoardPngBytes(pixelRatio: pixelRatio);

      if (dialogOpened) {
        dialogOpened = false;
        if (mounted) {
          navigator.pop();
        }
      }

      if (pngBytes == null || pngBytes.isEmpty) {
        if (!mounted) return false;
        messenger.showSnackBar(
          const SnackBar(content: Text('無法擷取白板畫面，仍保留為排班中')),
        );
        return false;
      }

      final action = await _showPngPreviewDialog(pngBytes);
      if (!mounted) return false;

      if (action == 'SHARED') {
        messenger.showSnackBar(
          const SnackBar(content: Text('已分享至 LINE 並標記為已排班')),
        );
        return true;
      }

      if (action != 'SAVE') {
        messenger.showSnackBar(
          const SnackBar(content: Text('已取消存入相簿，仍保留為排班中')),
        );
        return false;
      }

      final saveResult = await _savePngBytes(pngBytes);
      if (!mounted) return false;

      switch (saveResult.outcome) {
        case PngSaveOutcome.saved:
          final location = saveResult.location ?? '';
          messenger.showSnackBar(
            SnackBar(content: Text('已儲存截圖並標記為已排班：$location')),
          );
          return true;
        case PngSaveOutcome.permissionDenied:
          messenger.showSnackBar(
            const SnackBar(content: Text('未取得相簿權限，仍保留為排班中')),
          );
          await _showGalleryPermissionGuideDialog();
          return false;
        case PngSaveOutcome.failed:
          final reason = saveResult.errorMessage ?? '未知錯誤';
          messenger.showSnackBar(
            SnackBar(content: Text('存檔失敗（$reason），仍保留為排班中')),
          );
          return false;
      }
    } catch (e) {
      if (dialogOpened) {
        dialogOpened = false;
        if (mounted) {
          navigator.pop();
        }
      }
      if (!mounted) return false;
      messenger.showSnackBar(SnackBar(content: Text('截圖失敗（$e），仍保留為排班中')));
      return false;
    } finally {
      _isCapturingBoard = false;
    }
  }

  Future<void> _moveStaff(StaffTag staff, String fromKey, String toKey) async {
    if (fromKey == toKey) return;

    if (_scheduleStatus == ScheduleStatus.scheduled && mounted) {
      final shouldUpdate = await _confirmUpdateScheduledBoard(staff, toKey);
      if (!shouldUpdate || !mounted) return;
    }

    const nextStatus = ScheduleStatus.scheduling;

    setState(() {
      if (!_isFirstFloorCell(toKey)) {
        staff.roles.removeWhere(_isFirstFloorOnlyRole);
      }

      final isMovingFromLogisticsToLeft =
          fromKey == 'LOGISTICS' &&
          toKey != 'HEADER|一樓' &&
          toKey != 'LEAVE' &&
          toKey != 'LOGISTICS';
      if (isMovingFromLogisticsToLeft &&
          _logisticsOrderIndex(staff.name) != 999 &&
          !staff.roles.contains('後勤支援')) {
        staff.roles.insert(0, '後勤支援');
      }

      board[fromKey]?.removeWhere((e) => identical(e, staff));

      if (toKey == 'LEAVE') {
        staff.roles.clear();
        leaveCoverNames.remove(staff);
      }

      if (toKey == 'HEADER|一樓') {
        final addedName = leaveCoverNames.remove(staff)?.trim();
        if (staff.name == '李子瑄' && addedName != null && addedName.isNotEmpty) {
          board['HEADER|一樓'] = [
            StaffTag(name: addedName, color: const Color(0xFFE0F2FE)),
          ];
          final leaveList = board.putIfAbsent('LEAVE', () => <StaffTag>[]);
          leaveList.removeWhere((e) => identical(e, staff));
          leaveList.add(staff);
          _sortLeaveList(leaveList);
          _saveCurrentDay(nextStatus: nextStatus);
          return;
        }
        board['HEADER|一樓'] = [staff];
        _saveCurrentDay(nextStatus: nextStatus);
        return;
      }

      if (toKey == 'LOGISTICS' && _logisticsOrderIndex(staff.name) != 999) {
        staff.roles
          ..clear()
          ..add('後勤支援');
        leaveCoverNames.remove(staff);
      }

      final targetList = board.putIfAbsent(toKey, () => <StaffTag>[]);
      targetList.removeWhere((e) => identical(e, staff));
      targetList.add(staff);

      if (toKey == 'LOGISTICS') {
        targetList.sort(
          (a, b) => _logisticsOrderIndex(
            a.name,
          ).compareTo(_logisticsOrderIndex(b.name)),
        );
      } else if (toKey == 'LEAVE') {
        _sortLeaveList(targetList);
      }

      _saveCurrentDay(nextStatus: nextStatus);
    });
  }

  Future<void> _assignHeaderSlotStaffDialog() async {
    final allStaff = <StaffTag>[];
    for (final list in board.values) {
      for (final s in list) {
        if (!allStaff.any((e) => identical(e, s))) {
          allStaff.add(s);
        }
      }
    }

    final picked = await showLandscapeStaffInputDialog(
      context: context,
      title: '選擇或新增一樓表頭人名',
      fieldLabel: '直接輸入新名字',
      fieldHint: '例如：李子瑄',
      confirmLabel: '放入',
      existingStaff: allStaff,
    );

    if (picked == null || !mounted) return;
    setState(() {
      if (picked is StaffTag) {
        for (final entry in board.entries) {
          entry.value.removeWhere((e) => identical(e, picked));
        }
        final addedName = leaveCoverNames.remove(picked)?.trim();
        if (picked.name == '李子瑄' && addedName != null && addedName.isNotEmpty) {
          board['HEADER|一樓'] = [
            StaffTag(name: addedName, color: const Color(0xFFE0F2FE)),
          ];
          final leaveList = board.putIfAbsent('LEAVE', () => <StaffTag>[]);
          leaveList.add(picked);
          _sortLeaveList(leaveList);
        } else {
          board['HEADER|一樓'] = [picked];
        }
      } else if (picked is String && picked.trim().isNotEmpty) {
        board['HEADER|一樓'] = [StaffTag(name: picked.trim())];
      }
      _saveCurrentDay();
    });
  }

  Future<void> _editLeaveStaffActionDialog(StaffTag staff) async {
    final messenger = ScaffoldMessenger.of(context);

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('休假人員：${staff.name}'),
        content: const Text('請選擇要執行的操作：'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(dialogContext, 'RESIGN'),
            icon: const Icon(Icons.person_off_outlined, size: 18),
            label: const Text('人員離職'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, 'COLOR'),
            icon: const Icon(Icons.palette_outlined, size: 18),
            label: const Text('更改磁鐵顏色'),
          ),
        ],
      ),
    );

    if (action == null || !mounted) return;

    if (action == 'COLOR') {
      Color selectedColor = staff.color;
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (pickerContext, setDialogState) => AlertDialog(
            title: Text('更改「${staff.name}」磁鐵顏色'),
            content: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _magnetPalette.map((c) {
                final isSelected = c.toARGB32() == selectedColor.toARGB32();
                return InkWell(
                  onTap: () => setDialogState(() => selectedColor = c),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? Colors.black : Colors.black26,
                        width: isSelected ? 2.5 : 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('儲存'),
              ),
            ],
          ),
        ),
      );

      if (saved != true || !mounted) return;
      setState(() {
        final list = board['LEAVE'];
        if (list != null) {
          final idx = list.indexWhere((e) => identical(e, staff));
          if (idx != -1) {
            final updated = StaffTag(
              name: staff.name,
              roles: List<String>.from(staff.roles),
              color: selectedColor,
            );
            list[idx] = updated;
            final cover = leaveCoverNames.remove(staff);
            if (cover != null) {
              leaveCoverNames[updated] = cover;
            }
          }
        }
        _saveCurrentDay();
      });
      return;
    }

    if (action == 'RESIGN') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('離職警示'),
          content: Text(
            '確定「${staff.name}」已經離職嗎？\n'
            '確認後將從休假區移除此人員（若需復職可再透過「新增人員」加入）。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('尚未離職'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('確認離職'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;
      setState(() {
        board['LEAVE']?.removeWhere((e) => identical(e, staff));
        leaveCoverNames.remove(staff);
        _saveCurrentDay();
      });
      messenger.showSnackBar(
        SnackBar(content: Text('已將「${staff.name}」標記為離職並移除')),
      );
    }
  }

  Future<void> _editHeaderSlotTimeDialog() async {
    String selectedTime = _normalizeTimeInput(headerSlotTime) ?? '06:30';
    String? errorText;

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (pickerContext, setDialogState) {
          return AlertDialog(
            title: const Text('編輯一樓表頭時間標籤'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: _buildTimePickerControls(
                  dialogContext: dialogContext,
                  currentValue: selectedTime,
                  errorText: errorText,
                  onChanged: (next) {
                    setDialogState(() {
                      selectedTime = next;
                      errorText = _validateSlotTime(
                        next,
                        existingSlots: timeSlots.toSet(),
                      );
                    });
                  },
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, '__CLEAR__'),
                child: const Text('清空'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final err = _validateSlotTime(
                    selectedTime,
                    existingSlots: timeSlots.toSet(),
                  );
                  if (err != null) {
                    setDialogState(() => errorText = err);
                    return;
                  }
                  Navigator.pop(dialogContext, '__SAVE__');
                },
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );

    if (result == null || !mounted) return;

    if (result == '__CLEAR__') {
      setState(() {
        headerSlotTime = '';
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      final normalized = _normalizeTimeInput(selectedTime);
      if (normalized == null) return;
      setState(() {
        headerSlotTime = normalized;
        _saveCurrentDay();
      });
    }
  }

  Future<void> _editDateDialog() async {
    final initialDate = currentDate;
    final picked = await showDatePicker(
      context: context,
      locale: const Locale('zh', 'TW'),
      initialDate: initialDate,
      firstDate: DateTime(initialDate.year - 2, 1, 1),
      lastDate: DateTime(initialDate.year + 2, 12, 31),
      helpText: '選擇班表日期',
      cancelText: '取消',
      confirmText: '確定',
    );

    if (picked != null && mounted) {
      final target = ShiftBoardStorage.dateOnly(picked);
      if (target == currentDate) return;
      setState(() {
        _saveCurrentDay(nextStatus: _scheduleStatus);
        _loadOrInitForDate(target);
      });
    }
  }

  Future<void> _editHeadcountDialog() async {
    int tempLunch = lunchCount.clamp(0, 999);
    int tempNight = nightCount.clamp(0, 999);

    int lHundreds = tempLunch ~/ 100;
    int lTens = (tempLunch % 100) ~/ 10;
    int lOnes = tempLunch % 10;

    int dHundreds = tempNight ~/ 100;
    int dTens = (tempNight % 100) ~/ 10;
    int dOnes = tempNight % 10;

    final lH = FixedExtentScrollController(initialItem: lHundreds);
    final lT = FixedExtentScrollController(initialItem: lTens);
    final lO = FixedExtentScrollController(initialItem: lOnes);

    final dH = FixedExtentScrollController(initialItem: dHundreds);
    final dT = FixedExtentScrollController(initialItem: dTens);
    final dO = FixedExtentScrollController(initialItem: dOnes);

    void syncControllers(int lunchVal, int nightVal) {
      lHundreds = lunchVal ~/ 100;
      lTens = (lunchVal % 100) ~/ 10;
      lOnes = lunchVal % 10;
      dHundreds = nightVal ~/ 100;
      dTens = (nightVal % 100) ~/ 10;
      dOnes = nightVal % 10;

      lH.jumpToItem(lHundreds);
      lT.jumpToItem(lTens);
      lO.jumpToItem(lOnes);
      dH.jumpToItem(dHundreds);
      dT.jumpToItem(dTens);
      dO.jumpToItem(dOnes);
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (pickerContext, setDialogState) {
          int currentLunch() => lHundreds * 100 + lTens * 10 + lOnes;
          int currentNight() => dHundreds * 100 + dTens * 10 + dOnes;

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 16,
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            title: const Text('編輯午晚訂位人數'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Text(
                          '中午：${currentLunch()}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '晚上：${currentNight()}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _DigitWheel(
                                controller: lH,
                                label: '百',
                                onChanged: (v) =>
                                    setDialogState(() => lHundreds = v),
                              ),
                              _DigitWheel(
                                controller: lT,
                                label: '十',
                                onChanged: (v) =>
                                    setDialogState(() => lTens = v),
                              ),
                              _DigitWheel(
                                controller: lO,
                                label: '個',
                                onChanged: (v) =>
                                    setDialogState(() => lOnes = v),
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 1,
                            height: 76,
                            color: Colors.black12,
                          ),
                          const SizedBox(width: 8),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _DigitWheel(
                                controller: dH,
                                label: '百',
                                onChanged: (v) =>
                                    setDialogState(() => dHundreds = v),
                              ),
                              _DigitWheel(
                                controller: dT,
                                label: '十',
                                onChanged: (v) =>
                                    setDialogState(() => dTens = v),
                              ),
                              _DigitWheel(
                                controller: dO,
                                label: '個',
                                onChanged: (v) =>
                                    setDialogState(() => dOnes = v),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setDialogState(() => syncControllers(0, 0));
                },
                child: const Text('清除人數'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  tempLunch = currentLunch();
                  tempNight = currentNight();
                  Navigator.pop(dialogContext, '__SAVE__');
                },
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );

    for (final c in [lH, lT, lO, dH, dT, dO]) {
      c.dispose();
    }

    if (result == '__SAVE__' && mounted) {
      setState(() {
        lunchCount = tempLunch;
        nightCount = tempNight;
        _saveCurrentDay();
      });
    }
  }

  Future<void> _editOrAddTimeSlot(int index) async {
    final currentTime = timeSlots[index];
    String selectedTime = _normalizeTimeInput(currentTime) ?? currentTime;
    String? errorText;

    final action = await showDialog<({String type, String value})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (pickerContext, setDialogState) {
          return AlertDialog(
            title: Text('管理時間段（$currentTime）'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTimePickerControls(
                      dialogContext: dialogContext,
                      currentValue: selectedTime,
                      errorText: errorText,
                      onChanged: (next) {
                        setDialogState(() {
                          selectedTime = next;
                          errorText = _validateSlotTime(
                            next,
                            existingSlots: timeSlots.toSet(),
                            ignoreSlot: currentTime,
                          );
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        FilledButton(
                          onPressed: () {
                            final err = _validateSlotTime(
                              selectedTime,
                              existingSlots: timeSlots.toSet(),
                              ignoreSlot: currentTime,
                            );
                            if (err != null) {
                              setDialogState(() => errorText = err);
                              return;
                            }
                            Navigator.pop(dialogContext, (
                              type: 'RENAME',
                              value: selectedTime,
                            ));
                          },
                          child: const Text('更新時間'),
                        ),
                        FilledButton.tonal(
                          onPressed: () {
                            final err = _validateSlotTime(
                              selectedTime,
                              existingSlots: timeSlots.toSet(),
                            );
                            if (err != null) {
                              setDialogState(() => errorText = err);
                              return;
                            }
                            Navigator.pop(dialogContext, (
                              type: 'INSERT',
                              value: selectedTime,
                            ));
                          },
                          child: const Text('新增時間'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (timeSlots.length > 1)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () =>
                      Navigator.pop(dialogContext, (type: 'DELETE', value: '')),
                  child: const Text('移除此列'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
            ],
          );
        },
      ),
    );

    if (action == null || !mounted) return;

    setState(() {
      if (action.type == 'RENAME') {
        final nextTime = _normalizeTimeInput(action.value) ?? action.value;
        if (nextTime == currentTime) return;
        for (final z in zones) {
          final oldKey = '$currentTime|$z';
          final newKey = '$nextTime|$z';
          final moving = board.remove(oldKey);
          if (moving != null && moving.isNotEmpty) {
            board.putIfAbsent(newKey, () => <StaffTag>[]).addAll(moving);
          }
          board.putIfAbsent(newKey, () => <StaffTag>[]);
        }
        timeSlots[index] = nextTime;
      } else if (action.type == 'INSERT') {
        final nextTime = _normalizeTimeInput(action.value) ?? action.value;
        if (!timeSlots.contains(nextTime)) {
          timeSlots.insert(index + 1, nextTime);
          for (final z in zones) {
            board.putIfAbsent('$nextTime|$z', () => <StaffTag>[]);
          }
        }
      } else if (action.type == 'DELETE') {
        board.putIfAbsent('LEAVE', () => <StaffTag>[]);
        for (final z in zones) {
          final key = '$currentTime|$z';
          final moving = board.remove(key);
          if (moving != null && moving.isNotEmpty) {
            board['LEAVE']!.addAll(moving);
          }
        }
        _sortLeaveList(board['LEAVE']!);
        timeSlots.removeAt(index);
      }
      _saveCurrentDay();
    });
  }

  Future<void> _addStaffDialog() async {
    final result = await showLandscapeStaffInputDialog(
      context: context,
      title: '新增人員',
      fieldLabel: '姓名',
      fieldHint: '例如：王小明',
      confirmLabel: '加入',
      palette: _magnetPalette,
    );

    if (result is! ({String name, Color color}) || !mounted) return;
    final name = result.name.trim();
    final selectedColor = result.color;
    if (name.isEmpty) return;

    final normalizedInput = _normalizeName(name);
    final duplicateLocations = <String>[];
    for (final entry in board.entries) {
      final hasMatch = entry.value.any(
        (staff) => _normalizeName(staff.name) == normalizedInput,
      );
      if (hasMatch) {
        duplicateLocations.add(_cellLabel(entry.key));
      }
    }

    if (duplicateLocations.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('發現同名人員'),
          content: Text(
            '白板上已有「$name」（位於：${duplicateLocations.join('、')}）。\n'
            '確定仍要新增一張同名磁鐵到休假區嗎？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('仍要加入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      final leaveList = board.putIfAbsent('LEAVE', () => <StaffTag>[]);
      leaveList.add(StaffTag(name: name, color: selectedColor));
      _sortLeaveList(leaveList);
      _saveCurrentDay();
    });
  }

  Future<void> _editRole(StaffTag staff, String cellKey) async {
    const int maxRoles = 4;
    final List<String> tempRoles = _sortRoles(staff.roles);
    final otherHosts = _existingHostsInCell(cellKey, exclude: staff);
    final isFirstFloor = _isFirstFloorCell(cellKey);
    final sortedQuickRoles = _sortRoles(quickRoles);

    Future<String?> promptCustomRole(BuildContext dialogContext) async {
      final controller = TextEditingController();
      final customRole = await showDialog<String>(
        context: dialogContext,
        builder: (innerContext) => AlertDialog(
          title: const Text('新增自訂崗位'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: '輸入自訂崗位名稱',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onSubmitted: (value) => Navigator.pop(innerContext, value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(innerContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(innerContext, controller.text.trim()),
              child: const Text('加入'),
            ),
          ],
        ),
      );
      controller.dispose();
      return customRole;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (pickerContext, setDialogState) {
          final wantsHost = tempRoles.any(_isHostRole);
          final hasHostConflict = wantsHost && otherHosts.isNotEmpty;
          final restricted = isFirstFloor
              ? const <String>[]
              : _restrictedRolesIn(tempRoles);
          final reachedLimit = tempRoles.length >= maxRoles;

          void addRole(String value) {
            final r = value.trim();
            if (r.isEmpty || tempRoles.contains(r) || reachedLimit) {
              return;
            }
            setDialogState(() {
              final next = _sortRoles([...tempRoles, r]);
              tempRoles
                ..clear()
                ..addAll(next);
            });
          }

          return AlertDialog(
            title: Text('「${staff.name}」的崗位（${tempRoles.length}/$maxRoles）'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasHostConflict) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          border: Border.all(color: const Color(0xFFEA580C)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: Color(0xFFEA580C),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '同一格已有「${otherHosts.map((e) => e.name).join('、')}」擔任樓主，儲存後將改由「${staff.name}」擔任。',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF9A3412),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (restricted.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          border: Border.all(color: const Color(0xFFDC2626)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline,
                              size: 18,
                              color: Color(0xFFDC2626),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '「${restricted.join('、')}」限一樓區域，目前在「${_cellLabel(cellKey)}」，儲存時會跳出提醒。',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF991B1B),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Text(
                      '快速選擇（點擊加入／取消）：',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ...sortedQuickRoles.map((r) {
                          final selected = tempRoles.contains(r);
                          final disabled = !selected && reachedLimit;
                          final isHost = _isHostRole(r);
                          final isLead = _isLeadRole(r);
                          final isAccent = isHost || isLead;
                          return FilterChip(
                            label: Text(
                              r,
                              style: TextStyle(
                                fontSize: 12,
                                color: selected && isAccent
                                    ? Colors.white
                                    : Colors.black87,
                                fontWeight: isAccent
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selected: selected,
                            selectedColor: isHost
                                ? const Color(0xFFDC2626)
                                : isLead
                                ? const Color(0xFF2563EB)
                                : null,
                            checkmarkColor: selected && isAccent
                                ? Colors.white
                                : null,
                            visualDensity: VisualDensity.compact,
                            onSelected: disabled
                                ? null
                                : (val) {
                                    setDialogState(() {
                                      if (val) {
                                        tempRoles.add(r);
                                      } else {
                                        tempRoles.remove(r);
                                      }
                                      final sorted = _sortRoles(tempRoles);
                                      tempRoles
                                        ..clear()
                                        ..addAll(sorted);
                                    });
                                  },
                          );
                        }),
                        ActionChip(
                          tooltip: reachedLimit ? '已達上限 $maxRoles 個' : '自訂崗位',
                          visualDensity: VisualDensity.compact,
                          label: const Icon(Icons.add, size: 16),
                          onPressed: reachedLimit
                              ? null
                              : () async {
                                  final custom = await promptCustomRole(
                                    pickerContext,
                                  );
                                  if (custom != null && custom.isNotEmpty) {
                                    addRole(custom);
                                  }
                                },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, '__SAVE__'),
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );

    if (result == '__SAVE__' && mounted) {
      final sortedRoles = _sortRoles(tempRoles);
      final restricted = isFirstFloor
          ? const <String>[]
          : _restrictedRolesIn(sortedRoles);
      if (restricted.isNotEmpty) {
        final decision = await _confirmFirstFloorOnlyRolesDialog(
          staffName: staff.name,
          targetKey: cellKey,
          restrictedRoles: restricted,
          contextDesc: '崗位設定儲存',
        );
        if (decision == null || decision == 'CANCEL' || !mounted) return;
        if (decision == 'STRIP') {
          sortedRoles.removeWhere(_isFirstFloorOnlyRole);
        }
      }

      if (!mounted) return;
      setState(() {
        if (sortedRoles.any(_isHostRole)) {
          _clearHostRoleFromCell(cellKey, exclude: staff);
        }
        staff.roles = _sortRoles(sortedRoles);
        _saveCurrentDay();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNarrowAppBar = MediaQuery.of(context).size.width < 640;
    final orientation = MediaQuery.orientationOf(context);
    final isLandscape = orientation == Orientation.landscape;
    final nameScale = isLandscape ? 1.2 : 1.0;

    late final String statusLabel;
    late final Color statusBgColor;
    late final Color statusBorderColor;
    late final Color statusTextColor;

    switch (_scheduleStatus) {
      case ScheduleStatus.unscheduled:
        statusLabel = '未排班';
        statusBgColor = const Color(0xFFF1F5F9);
        statusBorderColor = Colors.black26;
        statusTextColor = Colors.black54;
      case ScheduleStatus.scheduling:
        statusLabel = '排班中';
        statusBgColor = const Color(0xFFFFEDD5);
        statusBorderColor = const Color(0xFFEA580C);
        statusTextColor = const Color(0xFFC2410C);
      case ScheduleStatus.scheduled:
        statusLabel = '已排班';
        statusBgColor = const Color(0xFFDCFCE7);
        statusBorderColor = const Color(0xFF16A34A);
        statusTextColor = const Color(0xFF15803D);
    }

    return RepaintBoundary(
      key: _boardCaptureKey,
      child: ColoredBox(
        color: Colors.white,
        child: Scaffold(
          extendBody: false,
          resizeToAvoidBottomInset: true,
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            elevation: 0,
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(2),
              child: Divider(height: 2, thickness: 2, color: Colors.black),
            ),
            title: Row(
              children: [
                Tooltip(
                  message: '點擊修改日期',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: _editDateDialog,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Text(
                        dateLabel,
                        style: TextStyle(
                          color: const Color(0xFF0284C7),
                          fontWeight: FontWeight.bold,
                          fontSize: isNarrowAppBar ? 15 : 19.8,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: _scheduleStatus == ScheduleStatus.scheduling
                      ? '點擊標記為已排班並預覽截圖'
                      : '排班狀態',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _scheduleStatus == ScheduleStatus.scheduling
                        ? _confirmScheduledAndCapture
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusBgColor,
                        border: Border.all(
                          color: statusBorderColor,
                          width: 0.9,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: statusTextColor,
                        ),
                      ),
                    ),
                  ),
                ),
                if (!isNarrowAppBar)
                  Expanded(
                    child: Center(
                      child: Tooltip(
                        message: '點擊修改午晚人數',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: _editHeadcountDialog,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            child: Text(
                              '中午：$lunchCount  晚上：$nightCount',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF0284C7),
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                const SizedBox(width: 8),
                Flexible(
                  fit: FlexFit.loose,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isNarrowAppBar ? 140 : 240,
                    ),
                    child: Text(
                      '${widget.branchName} · ${widget.operatorName}',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
            actions: [
              if (isNarrowAppBar)
                IconButton(
                  tooltip: '修改午晚人數（午$lunchCount / 晚$nightCount）',
                  onPressed: _editHeadcountDialog,
                  icon: const Icon(Icons.groups_2_outlined, size: 20),
                ),
              IconButton(
                tooltip: '切換登入／班別',
                onPressed: _backToLogin,
                icon: const Icon(Icons.logout, size: 20),
              ),
              IconButton(
                tooltip: '新增人員',
                onPressed: _addStaffDialog,
                icon: const Icon(Icons.person_add, size: 20),
              ),
              IconButton(
                tooltip: '重設班表',
                onPressed: _confirmResetToLeave,
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 4),
            child: LayoutBuilder(
              builder: (bodyContext, constraints) {
                final availW = math.max(120.0, constraints.maxWidth);
                final availH = math.max(120.0, constraints.maxHeight);

                final leaveList = board['LEAVE'] ?? const <StaffTag>[];
                final leaveCount = leaveList.length;
                final leaveColumns = _computeLeaveColumns(
                  leaveCount,
                  isLandscape: isLandscape,
                  availWidth: availW,
                );
                final leaveWeight = _computeLeaveWeight(leaveColumns);
                final leaveRows = leaveCount == 0
                    ? 1
                    : (leaveCount / leaveColumns).ceil();

                final effectiveLogicalWidth = math.max(
                  _logicalBoardWidth,
                  _logicalBoardWidth + (leaveWeight - 1.85) * 68,
                );
                final innerLogicalWidth = effectiveLogicalWidth - _thickLine * 2;
                final colWidths = _computeColumnWidths(
                  innerLogicalWidth,
                  leaveColumns: leaveColumns,
                );
                final leftTableWidth =
                    colWidths[0] + colWidths[1] + colWidths[2] + colWidths[3];

                final rowHeights = timeSlots
                    .map((t) => _estimateRowHeight(t, colWidths))
                    .toList();
                final slotsTotalHeight =
                    rowHeights.fold<double>(0.0, (a, b) => a + b) +
                    math.max(0, timeSlots.length - 1) * _thinLine;

                final logisticsCount = board['LOGISTICS']?.length ?? 0;
                final contentBodyHeight = math.max(
                  slotsTotalHeight,
                  math.max(leaveRows * 54.0, logisticsCount * 64.0) + 28,
                );
                final baseLogicalHeight =
                    _headerHeight +
                    _thickLine +
                    contentBodyHeight +
                    _thickLine * 2;

                final widthScale = availW / effectiveLogicalWidth;
                final heightScale = availH / baseLogicalHeight;

                final scale = isLandscape
                    ? math
                          .min(
                            widthScale,
                            math.max(heightScale, widthScale * 0.96),
                          )
                          .clamp(0.25, 1.35)
                    : widthScale.clamp(0.25, 1.0);

                final scaledWidth = effectiveLogicalWidth * scale;
                final scaledContentHeight = baseLogicalHeight * scale;
                final needsScroll = scaledContentHeight > availH + 0.5;

                final bodyHeight = (!needsScroll && isLandscape)
                    ? math.max(
                        contentBodyHeight,
                        (availH / scale) - _headerHeight - _thickLine * 4,
                      )
                    : contentBodyHeight;
                final logicalTotalHeight =
                    _headerHeight + _thickLine + bodyHeight + _thickLine * 2;
                final finalScaledHeight = logicalTotalHeight * scale;

                _lastEffectiveLogicalWidth = effectiveLogicalWidth;
                _lastLogicalTotalHeight = logicalTotalHeight;
                _lastBodyHeight = bodyHeight;
                _lastLeaveColumns = leaveColumns;
                _lastNameScale = nameScale;
                _lastColWidths = List<double>.from(colWidths);
                _lastRowHeights = List<double>.from(rowHeights);

                return SingleChildScrollView(
                  controller: _verticalScrollController,
                  physics: needsScroll
                      ? const ClampingScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  child: SizedBox(
                    width: availW,
                    height: math.max(availH, finalScaledHeight),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: scaledWidth,
                        height: finalScaledHeight,
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minWidth: effectiveLogicalWidth,
                          maxWidth: effectiveLogicalWidth,
                          minHeight: logicalTotalHeight,
                          maxHeight: logicalTotalHeight,
                          child: Transform.scale(
                            scale: scale,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: effectiveLogicalWidth,
                              height: logicalTotalHeight,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  border: Border.all(
                                    color: _lineColor,
                                    width: _thickLine,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      height: _headerHeight,
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _headerCell(
                                            '時間',
                                            width: colWidths[0],
                                          ),
                                          _floorHeaderWithSlot(
                                            width: colWidths[1],
                                            nameScale: nameScale,
                                          ),
                                          _headerCell(
                                            '二樓',
                                            width: colWidths[2],
                                          ),
                                          _headerCell(
                                            '三樓',
                                            width: colWidths[3],
                                          ),
                                          _headerCell(
                                            '後勤',
                                            width: colWidths[4],
                                          ),
                                          _headerCell(
                                            '休假',
                                            width: colWidths[5],
                                            showRightBorder: false,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Divider(
                                      height: _thickLine,
                                      thickness: _thickLine,
                                      color: _lineColor,
                                    ),
                                    SizedBox(
                                      height: bodyHeight,
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          SizedBox(
                                            width: leftTableWidth,
                                            child: Table(
                                              border: const TableBorder(
                                                verticalInside: BorderSide(
                                                  color: _lineColor,
                                                  width: _thickLine,
                                                ),
                                                horizontalInside: BorderSide(
                                                  color: _lineColor,
                                                  width: _thinLine,
                                                ),
                                              ),
                                              columnWidths: {
                                                0: FixedColumnWidth(
                                                  colWidths[0],
                                                ),
                                                1: FixedColumnWidth(
                                                  colWidths[1],
                                                ),
                                                2: FixedColumnWidth(
                                                  colWidths[2],
                                                ),
                                                3: FixedColumnWidth(
                                                  colWidths[3],
                                                ),
                                              },
                                              children: List.generate(
                                                timeSlots.length,
                                                (idx) {
                                                  final t = timeSlots[idx];
                                                  final rowH = rowHeights[idx];
                                                  return TableRow(
                                                    children: [
                                                      Container(
                                                        constraints:
                                                            BoxConstraints(
                                                              minHeight: rowH,
                                                            ),
                                                        color: const Color(
                                                          0xFFF8FAFC,
                                                        ),
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              vertical: 6,
                                                              horizontal: 3,
                                                            ),
                                                        child: Center(
                                                          child: _timeMagnet(
                                                            idx,
                                                            t,
                                                          ),
                                                        ),
                                                      ),
                                                      ...zones
                                                          .asMap()
                                                          .entries
                                                          .map(
                                                            (e) => TableCell(
                                                              verticalAlignment:
                                                                  TableCellVerticalAlignment
                                                                      .fill,
                                                              child: _tableCell(
                                                                '$t|${e.value}',
                                                                rowSpanHeight:
                                                                    rowH,
                                                                columnWidth:
                                                                    colWidths[e
                                                                            .key +
                                                                        1],
                                                                nameScale:
                                                                    nameScale,
                                                                leaveColumns:
                                                                    leaveColumns,
                                                              ),
                                                            ),
                                                          ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ),
                                          ),
                                          Container(
                                            width: colWidths[4],
                                            decoration: const BoxDecoration(
                                              color: Colors.white,
                                              border: Border(
                                                left: BorderSide(
                                                  color: _lineColor,
                                                  width: _thickLine,
                                                ),
                                                right: BorderSide(
                                                  color: _lineColor,
                                                  width: _thickLine,
                                                ),
                                                bottom: BorderSide(
                                                  color: _lineColor,
                                                  width: _thickLine,
                                                ),
                                              ),
                                            ),
                                            child: _tableCell(
                                              'LOGISTICS',
                                              rowSpanHeight: bodyHeight,
                                              columnWidth: colWidths[4],
                                              nameScale: nameScale,
                                              leaveColumns: leaveColumns,
                                            ),
                                          ),
                                          Container(
                                            width: colWidths[5],
                                            decoration: const BoxDecoration(
                                              color: Colors.white,
                                              border: Border(
                                                bottom: BorderSide(
                                                  color: _lineColor,
                                                  width: _thickLine,
                                                ),
                                              ),
                                            ),
                                            child: _tableCell(
                                              'LEAVE',
                                              rowSpanHeight: bodyHeight,
                                              columnWidth: colWidths[5],
                                              nameScale: nameScale,
                                              leaveColumns: leaveColumns,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _floorHeaderWithSlot({
    required double width,
    required double nameScale,
  }) {
    final headerStaff = board['HEADER|一樓'] ?? const <StaffTag>[];
    final labelText = headerStaff.isEmpty
        ? '人員'
        : headerStaff.map((s) => s.name).join('、');
    final isLeeHeader = headerStaff.any((s) => s.name.trim() == '李子瑄');

    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: const BoxDecoration(
          border: Border(
            right: BorderSide(color: _lineColor, width: _thickLine),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(3),
                    onTap: _editHeaderSlotTimeDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: headerSlotTime.isEmpty
                            ? const Color(0xFFF1F5F9)
                            : const Color(0xFFFEF3C7),
                        border: Border.all(color: Colors.black38, width: 0.8),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        headerSlotTime.isEmpty ? '時間' : headerSlotTime,
                        style: const TextStyle(
                          fontSize: _headerSlotTimeFontSize,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  DragTarget<DragPayload>(
                    key: const ValueKey('target-HEADER|一樓'),
                    onWillAcceptWithDetails: (details) =>
                        details.data.fromKey != 'HEADER|一樓',
                    onAcceptWithDetails: (details) {
                      _moveStaff(
                        details.data.staff,
                        details.data.fromKey,
                        'HEADER|一樓',
                      );
                    },
                    builder: (targetContext, candidate, _) {
                      final active = candidate.isNotEmpty;
                      return InkWell(
                        borderRadius: BorderRadius.circular(3),
                        onTap: _assignHeaderSlotStaffDialog,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 58),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFFE0F2FE)
                                : (headerStaff.isEmpty
                                      ? Colors.white
                                      : headerStaff.first.color),
                            border: Border.all(
                              color: active
                                  ? const Color(0xFF0284C7)
                                  : Colors.black45,
                              width: active ? 1.5 : 0.8,
                            ),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            labelText,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: isLeeHeader
                                  ? _headerSlotTimeFontSize
                                  : _defaultNameFontSize,
                              fontWeight: FontWeight.bold,
                              color: headerStaff.isEmpty
                                  ? Colors.black45
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const Text(
              '一樓',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeMagnet(int index, String time) {
    return Tooltip(
      message: '點擊修改或新增時段',
      child: InkWell(
        borderRadius: BorderRadius.circular(3),
        onTap: () => _editOrAddTimeSlot(index),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              border: Border.all(color: Colors.black54, width: 0.9),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              time,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: _timeMagnetFontSize,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerCell(
    String text, {
    required double width,
    bool showRightBorder = true,
  }) {
    return SizedBox(
      width: width,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            right: showRightBorder
                ? const BorderSide(color: _lineColor, width: _thickLine)
                : BorderSide.none,
          ),
        ),
        child: Center(
          child: Text(
            text,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
        ),
      ),
    );
  }

  Widget _tableCell(
    String cellKey, {
    double? rowSpanHeight,
    double? columnWidth,
    required double nameScale,
    required int leaveColumns,
  }) {
    final list = board[cellKey] ?? const <StaffTag>[];
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';
    final isCentered =
        isNarrowSide || cellKey.endsWith('|二樓') || cellKey.endsWith('|三樓');

    final leaveCols = isLeave ? leaveColumns : 1;
    final horizontalPad = isLeave ? 4.0 : (isNarrowSide ? 4.0 : 6.0);
    const gap = 4.0;
    final rawAvail = columnWidth == null
        ? null
        : (columnWidth - horizontalPad * 2 - gap * (leaveCols - 1));
    final leaveSlotWidth = (isLeave && rawAvail != null && rawAvail > 0)
        ? (rawAvail / leaveCols).clamp(56.0, 148.0)
        : null;

    return DragTarget<DragPayload>(
      key: ValueKey('target-$cellKey'),
      hitTestBehavior: HitTestBehavior.opaque,
      onWillAcceptWithDetails: (details) => details.data.fromKey != cellKey,
      onAcceptWithDetails: (details) {
        _moveStaff(details.data.staff, details.data.fromKey, cellKey);
      },
      builder: (targetContext, candidate, _) {
        final active = candidate.isNotEmpty;
        Widget content;
        if (isLeave) {
          const double estimatedRowHeight = 52.0;
          final double usableHeight = (rowSpanHeight ?? _rowMinHeight) - 12.0;
          final int maxRows = (usableHeight / estimatedRowHeight).floor().clamp(
            2,
            20,
          );
          final int capacity = leaveCols * maxRows;
          final bool hasOverflow = !_leaveExpanded && list.length > capacity;
          final int visibleCount = hasOverflow
              ? math.max(1, capacity - 1)
              : list.length;
          final int hiddenCount = math.max(0, list.length - visibleCount);

          final visibleItems = list.take(visibleCount).toList();
          final columns = List.generate(leaveCols, (_) => <Widget>[]);
          final int rowsPerCol = (visibleItems.length / leaveCols).ceil().clamp(
            1,
            maxRows,
          );

          for (var i = 0; i < visibleItems.length; i++) {
            final colIdx = (i ~/ rowsPerCol).clamp(0, leaveCols - 1);
            final s = visibleItems[i];
            columns[colIdx].add(
              SizedBox(
                width: leaveSlotWidth,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _draggableChip(s, cellKey, nameScale: nameScale),
                ),
              ),
            );
          }

          if (hasOverflow && hiddenCount > 0) {
            columns.last.add(
              SizedBox(
                width: leaveSlotWidth,
                child: ActionChip(
                  label: Text(
                    '+$hiddenCount',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Color(0xFF0369A1),
                    ),
                  ),
                  backgroundColor: const Color(0xFFE0F2FE),
                  side: const BorderSide(color: Color(0xFF0284C7)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _leaveExpanded = true),
                ),
              ),
            );
          } else if (_leaveExpanded && list.length > capacity) {
            columns.last.add(
              SizedBox(
                width: leaveSlotWidth,
                child: ActionChip(
                  label: const Text(
                    '收合',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11.5,
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _leaveExpanded = false),
                ),
              ),
            );
          }

          content = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < columns.length; c++) ...[
                  if (c > 0) const SizedBox(width: gap),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (var r = 0; r < columns[c].length; r++) ...[
                        if (r > 0) const SizedBox(height: 6),
                        columns[c][r],
                      ],
                    ],
                  ),
                ],
              ],
            ),
          );
        } else {
          content = Wrap(
            alignment: isCentered ? WrapAlignment.center : WrapAlignment.start,
            runAlignment: WrapAlignment.start,
            spacing: gap,
            runSpacing: 6,
            children: list
                .map(
                  (s) => ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: columnWidth == null
                          ? double.infinity
                          : math.max(82.0, columnWidth - horizontalPad * 2),
                    ),
                    child: _draggableChip(s, cellKey, nameScale: nameScale),
                  ),
                )
                .toList(),
          );
        }

        return Container(
          width: columnWidth,
          constraints: BoxConstraints(
            minHeight: rowSpanHeight ?? _rowMinHeight,
          ),
          padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 6),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFE0F2FE) : Colors.white,
            border: active
                ? Border.all(color: const Color(0xFF0284C7), width: 2)
                : null,
          ),
          child: Align(
            alignment: isCentered ? Alignment.topCenter : Alignment.topLeft,
            child: content,
          ),
        );
      },
    );
  }

  Widget _draggableChip(
    StaffTag s,
    String cellKey, {
    required double nameScale,
  }) {
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';

    VoidCallback? onTapAction;
    if (isLeave) {
      onTapAction = () => _editLeaveStaffActionDialog(s);
    } else if (!isNarrowSide) {
      onTapAction = () => _editRole(s, cellKey);
    }

    final lockedChipWidth = _computeChipWidth(s, cellKey);
    final chipWidget = _chip(s, cellKey, nameScale: nameScale);
    final tappableChip = onTapAction == null
        ? chipWidget
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTapAction,
            child: chipWidget,
          );

    return Draggable<DragPayload>(
      data: DragPayload(staff: s, fromKey: cellKey),
      onDragStarted: _stopAutoScroll,
      onDragUpdate: (details) => _updateAutoScroll(details.globalPosition),
      onDragEnd: (_) => _stopAutoScroll(),
      onDragCompleted: _stopAutoScroll,
      feedback: IgnorePointer(
        child: SizedBox(
          width: lockedChipWidth,
          child: Material(
            color: Colors.transparent,
            child: Opacity(opacity: 0.92, child: chipWidget),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: chipWidget),
      child: tappableChip,
    );
  }

  Widget _chip(StaffTag s, String cellKey, {required double nameScale}) {
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';
    final displayRoles = isNarrowSide
        ? const <String>[]
        : _sortRoles(s.roles).take(4).toList();
    final hasRole = displayRoles.isNotEmpty;
    final coverName = isLeave ? leaveCoverNames[s] : null;
    final hasCover = coverName != null && coverName.isNotEmpty;
    final hasViolation =
        !_isFirstFloorCell(cellKey) && s.roles.any(_isFirstFloorOnlyRole);

    const double chipMinWidth = 78;
    final EdgeInsets namePadding = isNarrowSide
        ? const EdgeInsets.symmetric(horizontal: 5, vertical: 3)
        : const EdgeInsets.symmetric(horizontal: 6, vertical: 4);
    final isLee = s.name.trim() == '李子瑄';
    final double nameFontSize = (!isLeave && isLee)
        ? _headerSlotTimeFontSize
        : _defaultNameFontSize;
    final double coverFontSize = isNarrowSide ? 9.5 : 10;

    final lockedChipWidth = _computeChipWidth(s, cellKey);

    final chipColumn = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: chipMinWidth,
        maxWidth: lockedChipWidth,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...displayRoles.asMap().entries.map((entry) {
            final isTop = entry.key == 0;
            final role = entry.value;
            final borderColor = _roleBorderColor(role);
            return Container(
              height: 19,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: _roleBgColor(role),
                border: Border(
                  top: BorderSide(color: borderColor, width: 0.8),
                  left: BorderSide(color: borderColor, width: 0.8),
                  right: BorderSide(color: borderColor, width: 0.8),
                ),
                borderRadius: isTop
                    ? const BorderRadius.vertical(top: Radius.circular(3))
                    : BorderRadius.zero,
              ),
              child: Text(
                role,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: _roleTextColor(role),
                ),
              ),
            );
          }),
          Container(
            height: 28,
            alignment: Alignment.center,
            padding: namePadding,
            decoration: BoxDecoration(
              color: s.color,
              border: Border.all(color: Colors.black45, width: 0.8),
              borderRadius: hasRole
                  ? const BorderRadius.vertical(bottom: Radius.circular(3))
                  : hasCover
                  ? const BorderRadius.vertical(top: Radius.circular(3))
                  : BorderRadius.circular(3),
            ),
            child: Text(
              s.name,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: nameFontSize,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ),
          if (hasCover)
            Container(
              height: 18,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2FE),
                border: Border.all(color: const Color(0xFF0284C7), width: 0.8),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(3),
                ),
              ),
              child: Text(
                coverName,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: coverFontSize,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF0369A1),
                ),
              ),
            ),
        ],
      ),
    );

    if (!hasViolation) return chipColumn;

    return Tooltip(
      message: '一樓限定崗位不在一樓區域',
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: const Color(0xFFDC2626), width: 2),
        ),
        child: chipColumn,
      ),
    );
  }
}
