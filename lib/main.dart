import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  runApp(const ShiftBoardApp());
}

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

  static const List<String> supportedBranches = ['菜園旗艦店', '探吉-北大', '探吉-竹北'];

  static const List<String> departments = ['外場', '內場'];

  static const List<String> gardenFlagshipSupervisors = [
    'Ricky-紳哥',
    '吳傳民',
    '白勝安',
  ];

  static const List<String> standardBranchSupervisors = [
    'Ricky-紳哥',
    '主管一號',
    '主管二號',
  ];

  static String normalizeBranch(String rawBranch) {
    final trimmed = rawBranch.trim();
    if (supportedBranches.contains(trimmed)) {
      return trimmed;
    }
    return supportedBranches.first;
  }

  static List<String> supervisorsForBranch(String rawBranch) {
    final key = normalizeBranch(rawBranch);
    if (key == '菜園旗艦店') {
      return gardenFlagshipSupervisors;
    }
    return standardBranchSupervisors;
  }

  static String branchName = '菜園旗艦店';
  static String department = '外場';
  static String operatorName = 'Ricky-紳哥';
  static String presetId = 'lunch';
  static DateTime selectedDate = DateTime(2026, 12, 19);
  static bool rememberBranch = true;

  static final Map<String, String> branchPins = <String, String>{
    '菜園旗艦店': '1234',
    '探吉-北大': '1234',
    '探吉-竹北': '1234',
  };

  static final Set<String> verifiedBranches = <String>{};

  static String pinForBranch(String rawBranch) {
    final key = normalizeBranch(rawBranch);
    return branchPins[key] ?? defaultPin;
  }

  static void setPinForBranch(String rawBranch, String newPin) {
    final key = normalizeBranch(rawBranch);
    branchPins[key] = newPin.trim();
    verifiedBranches.remove(key);
  }

  static bool isBranchVerified(String rawBranch) {
    return verifiedBranches.contains(normalizeBranch(rawBranch));
  }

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
    switch (SavedBranchSession.normalizeBranch(rawBranch)) {
      case '探吉-竹北':
        return BranchRosterPreset(
          timeSlots: ['09:30', '11:00', '11:30', '12:00'],
          preferredLeaveOrder: [
            '林宥辰',
            '周佳穎',
            '許哲維',
            '簡珮珊',
            '鄭宇翔',
            '洪姿婷',
            '賴冠宇',
            '曾怡君',
            '蕭柏翰',
            '蘇郁涵',
          ],
          board: {
            'HEADER|一樓': [StaffTag(name: '周佳穎')],
            '09:30|一樓': [
              StaffTag(name: '林宥辰', roles: ['樓主', '櫃台']),
              StaffTag(name: '許哲維', roles: ['菜口吧檯']),
            ],
            '09:30|二樓': [
              StaffTag(name: '簡珮珊', roles: ['飯菜統籌']),
            ],
            '09:30|三樓': [],
            '11:00|一樓': [
              StaffTag(name: '鄭宇翔', roles: ['領檯']),
              StaffTag(name: '洪姿婷', roles: ['外帶']),
            ],
            '11:00|二樓': [StaffTag(name: '賴冠宇')],
            '11:00|三樓': [StaffTag(name: '曾怡君')],
            '11:30|一樓': [],
            '11:30|二樓': [],
            '11:30|三樓': [],
            '12:00|一樓': [
              StaffTag(name: '蕭柏翰', roles: ['巡樓層']),
            ],
            '12:00|二樓': [],
            '12:00|三樓': [],
            'LOGISTICS': [
              StaffTag(name: '蘇郁涵', roles: ['後勤支援']),
            ],
            'LEAVE': [
              StaffTag(name: '高士軒', color: Color(0xFFE0E7FF)),
              StaffTag(name: '方語柔', color: Color(0xFFE0E7FF)),
            ],
          },
        );

      case '菜園旗艦店':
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

      case '探吉-北大':
      default:
        return BranchRosterPreset(
          timeSlots: ['09:30', '10:30', '11:00', '12:00'],
          preferredLeaveOrder: [
            '陳柏宇',
            '林婉婷',
            '黃俊傑',
            '楊雅筑',
            '張家豪',
            '王詩涵',
            '蔡明翰',
            '李姿穎',
            '郭承翰',
            '沈佳蓉',
          ],
          board: {
            'HEADER|一樓': [StaffTag(name: '林婉婷')],
            '09:30|一樓': [
              StaffTag(name: '陳柏宇', roles: ['樓主', '櫃台']),
              StaffTag(name: '黃俊傑', roles: ['菜口吧檯']),
            ],
            '09:30|二樓': [
              StaffTag(name: '楊雅筑', roles: ['飯菜統籌']),
            ],
            '09:30|三樓': [],
            '10:30|一樓': [
              StaffTag(name: '張家豪', roles: ['領檯']),
              StaffTag(name: '王詩涵', roles: ['外帶']),
            ],
            '10:30|二樓': [StaffTag(name: '蔡明翰')],
            '10:30|三樓': [],
            '11:00|一樓': [
              StaffTag(name: '李姿穎', roles: ['開班巡檢']),
            ],
            '11:00|二樓': [],
            '11:00|三樓': [StaffTag(name: '郭承翰')],
            '12:00|一樓': [],
            '12:00|二樓': [],
            '12:00|三樓': [],
            'LOGISTICS': [
              StaffTag(name: '沈佳蓉', roles: ['後勤支援']),
            ],
            'LEAVE': [
              StaffTag(name: '游秉勳', color: Color(0xFFE0E7FF)),
              StaffTag(name: '徐嘉敏', color: Color(0xFFE0E7FF)),
            ],
          },
        );
    }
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
      title: '午班開班模式',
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
      title: '晚班交接模式',
      subtitle: '',
      badge: '晚班',
      defaultLunch: 0,
      defaultNight: 0,
      defaultHeaderSlotTime: '17:00',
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

  @override
  void initState() {
    super.initState();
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
    final savedOperator =
        _rememberBranch ? SavedBranchSession.operatorName : supervisors.first;
    _selectedOperator =
        supervisors.contains(savedOperator) ? savedOperator : supervisors.first;

    final savedPresetId =
        _rememberBranch ? SavedBranchSession.presetId : presets.first.id;
    _selectedPresetId = presets.any((p) => p.id == savedPresetId)
        ? savedPresetId
        : presets.first.id;
    _selectedDate = _rememberBranch
        ? SavedBranchSession.selectedDate
        : DateTime(2026, 12, 19);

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

    final isGardenFront = branch == '菜園旗艦店' && _selectedDepartment == '外場';

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ShiftBoardPage(
          branchName: branch,
          department: _selectedDepartment,
          operatorName: '$operatorName（$_selectedDepartment）',
          initialDate: _selectedDate,
          initialDateLabel: formatDateWithWeekday(_selectedDate),
          initialLunchCount: isGardenFront ? preset.defaultLunch : 0,
          initialNightCount: isGardenFront ? preset.defaultNight : 0,
          initialHeaderSlotTime:
              isGardenFront ? preset.defaultHeaderSlotTime : '',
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
        onTap: () => setState(() => _selectedPresetId = preset.id),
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
                labelText: '請輸入PIN碼',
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
                        const Text(
                          '請選擇模式',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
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

class ShiftBoardPage extends StatefulWidget {
  final String branchName;
  final String department;
  final String operatorName;
  final DateTime initialDate;
  final String initialDateLabel;
  final int initialLunchCount;
  final int initialNightCount;
  final String initialHeaderSlotTime;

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

  static const List<double> _baseColumnWeights = [
    1.0, // 時間
    4.5, // 一樓
    2.1, // 二樓
    2.0, // 三樓
    1.25, // 後勤
    1.95, // 休假（基準）
  ];

  static const double _logicalBoardWidth = 760.0;
  static const double _headerSlotTimeFontSize = 10.5;
  static const double _defaultNameFontSize = 16.0;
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

  bool _isScheduled = false;
  bool _leaveExpanded = false;

  Timer? _autoScrollTimer;
  double _autoScrollVelocity = 0;

  late DateTime currentDate;
  late String dateLabel;
  late int lunchCount;
  late int nightCount;
  late String headerSlotTime;

  static const double _headerHeight = 46;
  static const double _rowMinHeight = 72;
  static const Color _lineColor = Colors.black;
  static const double _thickLine = 2.0;
  static const double _thinLine = 1.0;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  bool _shouldKeepFullTemplate() {
    final normalizedBranch = SavedBranchSession.normalizeBranch(
      widget.branchName,
    );
    final isFront = widget.department == '外場' ||
        (widget.department.isEmpty && widget.operatorName.contains('外場'));
    return normalizedBranch == '菜園旗艦店' && isFront;
  }

  @override
  void dispose() {
    _stopAutoScroll();
    _verticalScrollController.dispose();
    super.dispose();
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
    final normalizedIgnore =
        ignoreSlot == null ? null : _normalizeTimeInput(ignoreSlot);
    final existingNormalized =
        existingSlots.map((e) => _normalizeTimeInput(e) ?? e.trim()).toSet();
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
    }.toList()
      ..sort();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final initial = _parseTimeOfDay(currentValue) ??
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
  }) {
    if (!isLandscape) {
      return leaveCount <= 3 ? 1 : 2;
    }

    int desiredCols;
    if (leaveCount <= 3) {
      desiredCols = 1;
    } else if (leaveCount <= 7) {
      desiredCols = 2;
    } else if (leaveCount <= 12) {
      desiredCols = 3;
    } else if (leaveCount <= 18) {
      desiredCols = 4;
    } else {
      desiredCols = 5;
    }

    int maxColsForLandscape = 5;
    if (availWidth < 720) {
      maxColsForLandscape = 3;
    } else if (availWidth < 920) {
      maxColsForLandscape = 4;
    }

    return math.min(desiredCols, maxColsForLandscape);
  }

  double _computeLeaveWeight(int leaveColumns) {
    switch (leaveColumns) {
      case 1:
        return 1.95;
      case 2:
        return 3.05;
      case 3:
        return 4.15;
      case 4:
        return 5.25;
      default:
        return 6.35;
    }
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

  void _saveCurrentDay() {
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
    _isScheduled = true;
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
              roles: List<String>.from(s.roles),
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

    final snapshot = ShiftBoardStorage.load(
      widget.branchName,
      widget.department,
      currentDate,
    );

    if (snapshot != null) {
      leaveCoverNames.clear();
      timeSlots
        ..clear()
        ..addAll(snapshot.timeSlots);
      board.clear();
      for (final entry in snapshot.board.entries) {
        board[entry.key] = entry.value.map((snap) {
          final tag = StaffTag(
            name: snap.name,
            roles: List<String>.from(snap.roles),
            color: Color(snap.colorValue),
          );
          final cover = snap.coverName;
          if (cover != null && cover.isNotEmpty) {
            leaveCoverNames[tag] = cover;
          }
          return tag;
        }).toList();
      }
      lunchCount = snapshot.lunchCount;
      nightCount = snapshot.nightCount;
      headerSlotTime = snapshot.headerSlotTime;
      _isScheduled = true;
      return;
    }

    _loadPresetBase();
    if (isInitialLoad && _shouldKeepFullTemplate()) {
      lunchCount = widget.initialLunchCount;
      nightCount = widget.initialNightCount;
      headerSlotTime = widget.initialHeaderSlotTime;
      _isScheduled = false;
    } else {
      lunchCount = 0;
      nightCount = 0;
      headerSlotTime = '';
      _resetAllToLeave();
      _isScheduled = false;
    }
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
      builder: (context) => AlertDialog(
        title: const Text('一樓限定崗位提醒'),
        content: SingleChildScrollView(
          child: Text(
            '$staffName 的「${restrictedRoles.join('、')}」只能在一樓區域，目前目標為「${_cellLabel(targetKey)}」（$contextDesc）。是否仍要保留？',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'CANCEL'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'STRIP'),
            child: const Text('移除限定崗位'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
            ),
            onPressed: () => Navigator.pop(context, 'KEEP'),
            child: const Text('仍要保留'),
          ),
        ],
      ),
    );
  }

  void _updateAutoScroll(Offset globalPosition) {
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
      final pos = _verticalScrollController.position;
      final target =
          (_verticalScrollController.offset + _autoScrollVelocity * 0.6).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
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
  }) _resetRuleForWeekday(int weekday) {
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
    final rule = _resetRuleForWeekday(currentDate.weekday);
    final excludedNormalized = rule.excludedNames.map(_normalizeName).toSet();

    final collected = <StaffTag>[];
    final keptEntries = <({String key, StaffTag staff})>[];
    StaffTag? matchedHeaderStaff;

    for (final entry in board.entries) {
      final key = entry.key;
      for (final staff in entry.value) {
        final isDuplicate =
            collected.any((existing) => identical(existing, staff)) ||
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

        if (excludedNormalized.contains(normName)) {
          keptEntries.add((key: key, staff: staff));
        } else {
          staff.roles.clear();
          leaveCoverNames.remove(staff);
          collected.add(staff);
        }
      }
    }

    final rankMap = <String, int>{
      for (var i = 0; i < preferredLeaveOrder.length; i++)
        _normalizeName(preferredLeaveOrder[i]): i,
    };
    final originalIndex = <StaffTag, int>{
      for (var i = 0; i < collected.length; i++) collected[i]: i,
    };

    collected.sort((a, b) {
      final rankA =
          rankMap[_normalizeName(a.name)] ?? preferredLeaveOrder.length;
      final rankB =
          rankMap[_normalizeName(b.name)] ?? preferredLeaveOrder.length;
      if (rankA != rankB) return rankA.compareTo(rankB);
      return originalIndex[a]!.compareTo(originalIndex[b]!);
    });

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
      final targetKey =
          validSlotKeys.contains(kept.key) ? kept.key : fallbackSlotKey;
      if (targetKey == 'HEADER|一樓') {
        board['HEADER|一樓'] = [kept.staff];
      } else {
        board[targetKey]!.add(kept.staff);
      }
    }

    board['LEAVE'] = collected;
  }

  Future<void> _confirmResetToLeave() async {
    final rule = _resetRuleForWeekday(currentDate.weekday);
    final headerStaffText = rule.headerStaffName ?? '依保留人員原位';
    final excludedText = rule.excludedNames.isEmpty
        ? '無（全部移至休假區）'
        : '保留 ${rule.excludedNames.join('、')}';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('確認重設班表？'),
        content: Text(
          '日期：$dateLabel\n'
          '• 表頭時間：${rule.headerTime}\n'
          '• 表頭人員：$headerStaffText\n'
          '• 休假區：$excludedText\n'
          '• 其餘人員清除崗位與代班名稱\n'
          '• 左側時間改為：${rule.slots.join('、')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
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
        _saveCurrentDay();
      });
    }
  }

  void _backToLogin() {
    _saveCurrentDay();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const LoginGatePage()),
    );
  }

  Future<void> _moveStaff(StaffTag staff, String fromKey, String toKey) async {
    if (fromKey == toKey) return;

    setState(() {
      if (!_isFirstFloorCell(toKey)) {
        staff.roles.removeWhere(_isFirstFloorOnlyRole);
      }
      board[fromKey]?.removeWhere((e) => identical(e, staff));

      if (toKey == 'HEADER|一樓') {
        final addedName = leaveCoverNames.remove(staff)?.trim();
        if (staff.name == '李子瑄' && addedName != null && addedName.isNotEmpty) {
          board['HEADER|一樓'] = [
            StaffTag(name: addedName, color: const Color(0xFFE0F2FE)),
          ];
          board.putIfAbsent('LEAVE', () => <StaffTag>[]).add(staff);
          _saveCurrentDay();
          return;
        }
        board['HEADER|一樓'] = [staff];
        _saveCurrentDay();
        return;
      }

      final targetList = board.putIfAbsent(toKey, () => <StaffTag>[]);
      targetList.removeWhere((e) => identical(e, staff));
      targetList.add(staff);
      _saveCurrentDay();
    });
  }

  Future<void> _assignHeaderSlotStaffDialog() async {
    final nameController = TextEditingController();
    final allStaff = <StaffTag>[];
    for (final list in board.values) {
      for (final s in list) {
        if (!allStaff.any((e) => identical(e, s))) {
          allStaff.add(s);
        }
      }
    }

    final picked = await showDialog<Object>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('選擇或新增一樓表頭人名'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320, maxHeight: 280),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: '直接輸入新名字',
                    hintText: '例如：李子瑄',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '或從現有人員選擇：',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: allStaff.map((s) {
                    return ActionChip(
                      label: Text(s.name, style: const TextStyle(fontSize: 12)),
                      onPressed: () => Navigator.pop(context, s),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final v = nameController.text.trim();
              if (v.isEmpty) return;
              Navigator.pop(context, v);
            },
            child: const Text('放入'),
          ),
        ],
      ),
    );

    final typedName = nameController.text.trim();
    nameController.dispose();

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
          board.putIfAbsent('LEAVE', () => <StaffTag>[]).add(picked);
        } else {
          board['HEADER|一樓'] = [picked];
        }
      } else if (picked is String && picked.isNotEmpty) {
        board['HEADER|一樓'] = [StaffTag(name: picked)];
      } else if (typedName.isNotEmpty) {
        board['HEADER|一樓'] = [StaffTag(name: typedName)];
      }
      _saveCurrentDay();
    });
  }

  Future<void> _editLeaveCoverName(StaffTag staff) async {
    final controller = TextEditingController(
      text: leaveCoverNames[staff] ?? '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('休假中的「${staff.name}」新增名字'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 260,
            child: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '新增名字（拖回一樓表頭時直接覆蓋）',
                hintText: '例如：林佳穎',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, '__CLEAR__'),
            child: const Text('清除'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, '__SAVE__'),
            child: const Text('儲存'),
          ),
        ],
      ),
    );

    final name = controller.text.trim();
    controller.dispose();

    if (result == '__CLEAR__') {
      setState(() {
        leaveCoverNames.remove(staff);
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      setState(() {
        if (name.isEmpty) {
          leaveCoverNames.remove(staff);
        } else {
          leaveCoverNames[staff] = name;
        }
        _saveCurrentDay();
      });
    }
  }

  Future<void> _editHeaderSlotTimeDialog() async {
    String selectedTime = _normalizeTimeInput(headerSlotTime) ?? '06:30';
    String? errorText;

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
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
                onPressed: () => Navigator.pop(context, '__CLEAR__'),
                child: const Text('清空'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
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
                  Navigator.pop(context, '__SAVE__');
                },
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );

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
        _saveCurrentDay();
        _loadOrInitForDate(target);
      });
    }
  }

  Future<void> _editHeadcountDialog() async {
    final lunchController = TextEditingController(text: lunchCount.toString());
    final nightController = TextEditingController(text: nightCount.toString());

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('編輯午晚訂位人數'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: lunchController,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: '中午人數',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nightController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '晚上人數',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, '__CLEAR__'),
            child: const Text('清除人數'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, '__SAVE__'),
            child: const Text('儲存'),
          ),
        ],
      ),
    );

    final parsedLunch = int.tryParse(lunchController.text.trim());
    final parsedNight = int.tryParse(nightController.text.trim());
    lunchController.dispose();
    nightController.dispose();

    if (result == '__CLEAR__') {
      setState(() {
        lunchCount = 0;
        nightCount = 0;
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      setState(() {
        if (parsedLunch != null && parsedLunch >= 0) lunchCount = parsedLunch;
        if (parsedNight != null && parsedNight >= 0) nightCount = parsedNight;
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
        builder: (context, setDialogState) {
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
                            Navigator.pop(
                              context,
                              (
                                type: 'RENAME',
                                value: selectedTime,
                              ),
                            );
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
                            Navigator.pop(
                              context,
                              (
                                type: 'INSERT',
                                value: selectedTime,
                              ),
                            );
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
                      Navigator.pop(context, (type: 'DELETE', value: '')),
                  child: const Text('移除此列'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
            ],
          );
        },
      ),
    );

    if (action == null) return;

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
        }
        timeSlots[index] = nextTime;
      } else if (action.type == 'INSERT') {
        final nextTime = _normalizeTimeInput(action.value) ?? action.value;
        if (!timeSlots.contains(nextTime)) {
          timeSlots.insert(index + 1, nextTime);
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
        timeSlots.removeAt(index);
      }
      _saveCurrentDay();
    });
  }

  Future<void> _addStaffDialog() async {
    final nameController = TextEditingController();
    final roleController = TextEditingController();

    String selectedTarget = 'LEAVE';
    Color selectedColor = const Color(0xFFF3F4F6);

    final List<Color> palette = [
      const Color(0xFFF3F4F6),
      const Color(0xFFFEE2E2),
      const Color(0xFFDBEAFE),
      const Color(0xFFDCFCE7),
      const Color(0xFFFEF3C7),
      const Color(0xFFFFEDD5),
      const Color(0xFFE0E7FF),
    ];

    final List<DropdownMenuItem<String>> targetItems = [
      const DropdownMenuItem(value: 'LEAVE', child: Text('休假（直欄）')),
      const DropdownMenuItem(value: 'LOGISTICS', child: Text('後勤（直欄）')),
      const DropdownMenuItem(value: 'HEADER|一樓', child: Text('一樓表頭槽')),
      ...timeSlots.expand(
        (t) => zones.map(
          (z) => DropdownMenuItem(value: '$t|$z', child: Text('$t  $z')),
        ),
      ),
    ];

    final added = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('新增人員'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: '姓名',
                        hintText: '例如：王小明',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedTarget,
                      menuMaxHeight: 240,
                      decoration: const InputDecoration(
                        labelText: '初始位置',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: targetItems,
                      onChanged: (v) {
                        if (v != null) {
                          setDialogState(() => selectedTarget = v);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: roleController,
                      decoration: const InputDecoration(
                        labelText: '崗位（選填，最多 4 個可用逗號分隔）',
                        hintText: '例如：樓主, 櫃台',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '磁鐵顏色：',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: palette.map((c) {
                        final isSelected = c == selectedColor;
                        return InkWell(
                          onTap: () => setDialogState(() => selectedColor = c),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color:
                                    isSelected ? Colors.black : Colors.black26,
                                width: isSelected ? 2.5 : 1,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  if (nameController.text.trim().isEmpty) return;
                  Navigator.pop(context, true);
                },
                child: const Text('加入'),
              ),
            ],
          );
        },
      ),
    );

    final name = nameController.text.trim();
    final parsedRoles = roleController.text
        .split(RegExp(r'[,，、]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .take(4)
        .toList();
    nameController.dispose();
    roleController.dispose();

    if (added == true) {
      final restricted = _restrictedRolesIn(parsedRoles);
      if (!_isFirstFloorCell(selectedTarget) &&
          restricted.isNotEmpty &&
          mounted) {
        final decision = await _confirmFirstFloorOnlyRolesDialog(
          staffName: name,
          targetKey: selectedTarget,
          restrictedRoles: restricted,
          contextDesc: '新增人員設定',
        );
        if (decision == null || decision == 'CANCEL' || !mounted) return;
        if (decision == 'STRIP') {
          parsedRoles.removeWhere(_isFirstFloorOnlyRole);
        }
      }

      setState(() {
        if (parsedRoles.any(_isHostRole)) {
          _clearHostRoleFromCell(selectedTarget);
        }
        board.putIfAbsent(selectedTarget, () => <StaffTag>[]);
        board[selectedTarget]!.add(
          StaffTag(name: name, roles: parsedRoles, color: selectedColor),
        );
        _saveCurrentDay();
      });
    }
  }

  Future<void> _editRole(StaffTag staff, String cellKey) async {
    const int maxRoles = 4;
    final List<String> tempRoles = List<String>.from(staff.roles);
    final controller = TextEditingController();
    final otherHosts = _existingHostsInCell(cellKey, exclude: staff);
    final isFirstFloor = _isFirstFloorCell(cellKey);

    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final wantsHost = tempRoles.any(_isHostRole);
          final hasHostConflict = wantsHost && otherHosts.isNotEmpty;
          final restricted =
              isFirstFloor ? const <String>[] : _restrictedRolesIn(tempRoles);

          void addRole(String value) {
            final r = value.trim();
            if (r.isEmpty ||
                tempRoles.contains(r) ||
                tempRoles.length >= maxRoles) {
              return;
            }
            setDialogState(() {
              tempRoles.add(r);
              controller.clear();
            });
          }

          return AlertDialog(
            title: Text('設定「${staff.name}」的崗位（${tempRoles.length}/$maxRoles）'),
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
                    if (tempRoles.isNotEmpty) ...[
                      const Text(
                        '目前崗位（由上而下顯示）：',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: tempRoles.map((r) {
                          return Chip(
                            label: Text(
                              r,
                              style: TextStyle(
                                fontSize: 12,
                                color: _roleTextColor(r),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: _roleBgColor(r),
                            deleteIconColor: _roleTextColor(r),
                            onDeleted: () =>
                                setDialogState(() => tempRoles.remove(r)),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: controller,
                            enabled: tempRoles.length < maxRoles,
                            decoration: InputDecoration(
                              hintText: tempRoles.length >= maxRoles
                                  ? '已達上限 $maxRoles 個'
                                  : '輸入自訂崗位',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            onSubmitted: addRole,
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.tonal(
                          onPressed: tempRoles.length >= maxRoles
                              ? null
                              : () => addRole(controller.text),
                          child: const Text('新增'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '快速選擇（點擊加入／取消）：',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: quickRoles.map((r) {
                        final selected = tempRoles.contains(r);
                        final disabled =
                            !selected && tempRoles.length >= maxRoles;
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
                          checkmarkColor:
                              selected && isAccent ? Colors.white : null,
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
                                  });
                                },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, '__DELETE__'),
                child: const Text('刪除人員'),
              ),
              TextButton(
                onPressed: () => setDialogState(() => tempRoles.clear()),
                child: const Text('全部清除'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, '__SAVE__'),
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );

    controller.dispose();

    if (result == '__DELETE__') {
      setState(() {
        board[cellKey]?.remove(staff);
        leaveCoverNames.remove(staff);
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      final restricted =
          isFirstFloor ? const <String>[] : _restrictedRolesIn(tempRoles);
      if (restricted.isNotEmpty && mounted) {
        final decision = await _confirmFirstFloorOnlyRolesDialog(
          staffName: staff.name,
          targetKey: cellKey,
          restrictedRoles: restricted,
          contextDesc: '崗位設定儲存',
        );
        if (decision == null || decision == 'CANCEL' || !mounted) return;
        if (decision == 'STRIP') {
          tempRoles.removeWhere(_isFirstFloorOnlyRole);
        }
      }

      setState(() {
        if (tempRoles.any(_isHostRole)) {
          _clearHostRoleFromCell(cellKey, exclude: staff);
        }
        staff.roles = tempRoles;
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

    return Scaffold(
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
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: _isScheduled
                    ? const Color(0xFFDCFCE7)
                    : const Color(0xFFF1F5F9),
                border: Border.all(
                  color:
                      _isScheduled ? const Color(0xFF16A34A) : Colors.black26,
                  width: 0.9,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _isScheduled ? '已排班' : '未排班',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color:
                      _isScheduled ? const Color(0xFF15803D) : Colors.black54,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '${widget.branchName} · ${widget.operatorName}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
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
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          '中午：$lunchCount  晚上：$nightCount',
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
              ),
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
        padding: const EdgeInsets.all(2),
        child: LayoutBuilder(
          builder: (context, constraints) {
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
            final leaveRows =
                leaveCount == 0 ? 1 : (leaveCount / leaveColumns).ceil();

            final effectiveLogicalWidth = math.max(
              _logicalBoardWidth,
              _logicalBoardWidth + (leaveWeight - 1.95) * 74,
            );
            final innerLogicalWidth = effectiveLogicalWidth - _thickLine * 2;
            final colWidths = _computeColumnWidths(
              innerLogicalWidth,
              leaveColumns: leaveColumns,
            );
            final leftTableWidth =
                colWidths[0] + colWidths[1] + colWidths[2] + colWidths[3];

            final logisticsCount = board['LOGISTICS']?.length ?? 0;
            final contentBodyHeight = math.max(
              math.max(leaveRows * 50.0, logisticsCount * 60.0) + 28,
              timeSlots.length * _rowMinHeight,
            );
            final baseLogicalHeight =
                _headerHeight + _thickLine + contentBodyHeight + _thickLine * 2;

            final widthScale = availW / effectiveLogicalWidth;
            final heightScale = availH / baseLogicalHeight;

            final scale = isLandscape
                ? math.min(widthScale, heightScale).clamp(0.25, 1.35)
                : widthScale.clamp(0.25, 1.0);

            final scaledWidth = effectiveLogicalWidth * scale;
            final scaledContentHeight = baseLogicalHeight * scale;
            final needsScroll = scaledContentHeight > availH + 0.5;

            final bodyHeight = (!needsScroll && isLandscape)
                ? math.max(
                    contentBodyHeight,
                    (availH / scale) - _headerHeight - _thickLine * 3,
                  )
                : contentBodyHeight;
            final logicalTotalHeight =
                _headerHeight + _thickLine + bodyHeight + _thickLine * 2;
            final finalScaledHeight = logicalTotalHeight * scale;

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
                                  height: bodyHeight,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        width: leftTableWidth,
                                        child: Table(
                                          border: TableBorder(
                                            verticalInside: const BorderSide(
                                              color: _lineColor,
                                              width: _thickLine,
                                            ),
                                            horizontalInside: const BorderSide(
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
                                          children: List.generate(
                                            timeSlots.length,
                                            (idx) {
                                              final t = timeSlots[idx];
                                              return TableRow(
                                                children: [
                                                  Container(
                                                    constraints:
                                                        const BoxConstraints(
                                                      minHeight: _rowMinHeight,
                                                    ),
                                                    color: const Color(
                                                      0xFFF8FAFC,
                                                    ),
                                                    padding: const EdgeInsets
                                                        .symmetric(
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
                                                  ...zones.map(
                                                    (z) => _tableCell(
                                                      '$t|$z',
                                                      nameScale: nameScale,
                                                      leaveColumns:
                                                          leaveColumns,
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
                                          border: Border(
                                            left: BorderSide(
                                              color: _lineColor,
                                              width: _thickLine,
                                            ),
                                            right: BorderSide(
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
                                      SizedBox(
                                        width: colWidths[5],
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
    );
  }

  Widget _floorHeaderWithSlot({
    required double width,
    required double nameScale,
  }) {
    final headerStaff = board['HEADER|一樓'] ?? const <StaffTag>[];
    final labelText =
        headerStaff.isEmpty ? '人員' : headerStaff.map((s) => s.name).join('、');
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
                    builder: (context, candidate, _) {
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
              boxShadow: const [
                BoxShadow(
                  color: Color(0x26000000),
                  offset: Offset(0, 1.5),
                  blurRadius: 1.5,
                ),
              ],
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
    final gap = isLeave ? 4.0 : (isNarrowSide ? 4.0 : 6.0);
    final leaveSlotWidth = (isLeave && columnWidth != null)
        ? ((columnWidth - horizontalPad * 2 - gap * (leaveCols - 1)) /
                leaveCols)
            .clamp(58.0, 148.0)
        : null;

    return DragTarget<DragPayload>(
      key: ValueKey('target-$cellKey'),
      hitTestBehavior: HitTestBehavior.translucent,
      onWillAcceptWithDetails: (details) => details.data.fromKey != cellKey,
      onAcceptWithDetails: (details) {
        _moveStaff(details.data.staff, details.data.fromKey, cellKey);
      },
      builder: (context, candidate, _) {
        final active = candidate.isNotEmpty;
        Widget content;
        if (isLeave) {
          const double estimatedRowHeight = 48.0;
          final double usableHeight = (rowSpanHeight ?? _rowMinHeight) - 12.0;
          final int maxRows = (usableHeight / estimatedRowHeight).floor().clamp(
                2,
                20,
              );
          final int capacity = leaveCols * maxRows;
          final bool hasOverflow = !_leaveExpanded && list.length > capacity;
          final int visibleCount =
              hasOverflow ? math.max(1, capacity - 1) : list.length;
          final int hiddenCount = math.max(0, list.length - visibleCount);

          content = Wrap(
            alignment: WrapAlignment.center,
            runAlignment: WrapAlignment.start,
            spacing: gap,
            runSpacing: 6,
            children: [
              ...list.take(visibleCount).map(
                    (s) => SizedBox(
                      width: leaveSlotWidth,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _draggableChip(s, cellKey, nameScale: nameScale),
                      ),
                    ),
                  ),
              if (hasOverflow && hiddenCount > 0)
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
              if (_leaveExpanded && list.length > capacity)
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
            ],
          );
        } else {
          content = Wrap(
            alignment: isCentered ? WrapAlignment.center : WrapAlignment.start,
            runAlignment: WrapAlignment.start,
            spacing: gap,
            runSpacing: 6,
            children: list
                .map((s) => _draggableChip(s, cellKey, nameScale: nameScale))
                .toList(),
          );
        }

        return AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          constraints: BoxConstraints(
            minHeight: rowSpanHeight ?? _rowMinHeight,
          ),
          padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 6),
          color: active ? const Color(0xFFE0F2FE) : Colors.white,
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
    return Draggable<DragPayload>(
      data: DragPayload(staff: s, fromKey: cellKey),
      onDragStarted: _stopAutoScroll,
      onDragUpdate: (details) => _updateAutoScroll(details.globalPosition),
      onDragEnd: (_) => _stopAutoScroll(),
      onDragCompleted: _stopAutoScroll,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(
          opacity: 0.9,
          child: _chip(s, cellKey, nameScale: nameScale),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.35,
        child: _chip(s, cellKey, nameScale: nameScale),
      ),
      child: _chip(s, cellKey, nameScale: nameScale),
    );
  }

  Widget _chip(StaffTag s, String cellKey, {required double nameScale}) {
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';
    final hideRole = isNarrowSide;
    final displayRoles = hideRole ? const <String>[] : s.roles.take(4).toList();
    final hasRole = displayRoles.isNotEmpty;
    final coverName = isLeave ? leaveCoverNames[s] : null;
    final hasCover = coverName != null && coverName.isNotEmpty;
    final hasViolation =
        !_isFirstFloorCell(cellKey) && s.roles.any(_isFirstFloorOnlyRole);

    const double chipMinWidth = 54;
    final EdgeInsets namePadding = isNarrowSide
        ? const EdgeInsets.symmetric(horizontal: 5, vertical: 3)
        : const EdgeInsets.symmetric(horizontal: 7, vertical: 3);
    final isLee = s.name.trim() == '李子瑄';
    final double nameFontSize =
        isLee ? _headerSlotTimeFontSize : _defaultNameFontSize;
    final double coverFontSize = isNarrowSide ? 9.5 : 10;

    final chipColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...displayRoles.asMap().entries.map((entry) {
          final isTop = entry.key == 0;
          final role = entry.value;
          final borderColor = _roleBorderColor(role);
          return Container(
            constraints: const BoxConstraints(minWidth: chipMinWidth),
            padding: EdgeInsets.symmetric(
              horizontal: nameFontSize >= 15 ? 6 : 5,
              vertical: nameFontSize >= 15 ? 2 : 1,
            ),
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
              overflow: TextOverflow.fade,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: nameFontSize,
                fontWeight: FontWeight.bold,
                color: _roleTextColor(role),
              ),
            ),
          );
        }),
        GestureDetector(
          onTap: () {
            if (isLeave && s.name == '李子瑄') {
              _editLeaveCoverName(s);
            } else if (!hideRole) {
              _editRole(s, cellKey);
            }
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: chipMinWidth),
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
              overflow: TextOverflow.fade,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: nameFontSize,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        if (hasCover)
          Container(
            constraints: const BoxConstraints(minWidth: chipMinWidth),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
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
              overflow: TextOverflow.fade,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: coverFontSize,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF0369A1),
              ),
            ),
          ),
      ],
    );

    if (!hasViolation) return chipColumn;

    return Tooltip(
      message: '一樓限定崗位不在一樓區域',
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: const Color(0xFFDC2626), width: 2),
          boxShadow: const [BoxShadow(color: Color(0x40DC2626), blurRadius: 4)],
        ),
        child: chipColumn,
      ),
    );
  }
}
