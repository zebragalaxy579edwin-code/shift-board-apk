import 'dart:async';
import 'package:material_ui/material_ui.dart';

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
      supportedLocales: const [
        Locale('zh', 'TW'),
        Locale('zh'),
        Locale('en'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const LoginGatePage(),
    );
  }
}

class SavedBranchSession {
  static const String defaultPin = '1234';

  static const List<String> supportedBranches = [
    '探吉-北大',
    '探吉-竹北',
    '菜園旗艦店',
  ];

  static const List<String> departments = [
    '內場',
    '外場',
  ];

  static const List<String> gardenFlagshipSupervisors = [
    '吳傳民',
    '白勝安',
    'Ricky-紳哥',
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

  static String branchName = '探吉-北大';
  static String department = '內場';
  static String operatorName = 'Ricky-紳哥';
  static String presetId = 'lunch';
  static DateTime selectedDate = DateTime(2026, 12, 19);
  static bool rememberBranch = true;

  static final Map<String, String> branchPins = <String, String>{
    '探吉-北大': '1234',
    '探吉-竹北': '1234',
    '菜園旗艦店': '1234',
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

  /// 依「分店 + 內場/外場」各自獨立清理，只保留 8 天內的紀錄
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
              StaffTag(name: '簡珮珊', roles: ['飯菜統籌'])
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
              StaffTag(name: '蕭柏翰', roles: ['巡樓層'])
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
          timeSlots: [
            '09:30',
            '10:30',
            '11:00',
            '12:00',
            '12:30',
            '13:00',
          ],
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
              StaffTag(name: '彭鳳珠', roles: ['飯菜統籌'])
            ],
            '09:30|三樓': [StaffTag(name: '蔡珈欣')],
            '10:30|一樓': [
              StaffTag(
                name: '趙  燦',
                roles: ['領檯'],
                color: Color(0xFFFEE2E2),
              ),
              StaffTag(
                name: '邱筠傑',
                roles: ['巡樓層'],
                color: Color(0xFFDBEAFE),
              ),
              StaffTag(
                name: '陳美杏',
                roles: ['外帶'],
                color: Color(0xFFDCFCE7),
              ),
            ],
            '10:30|二樓': [
              StaffTag(name: '曹雅婷', color: Color(0xFFFEE2E2)),
            ],
            '10:30|三樓': [StaffTag(name: '黃靖棱')],
            '11:00|一樓': [
              StaffTag(name: '張晏青'),
              StaffTag(name: '吳傳民'),
              StaffTag(name: '白勝安', roles: ['開班巡檢']),
            ],
            '11:00|二樓': [StaffTag(name: '劉長恩')],
            '11:00|三樓': [
              StaffTag(name: '盧思雯'),
              StaffTag(name: '林苡甄'),
            ],
            '12:00|一樓': [
              StaffTag(name: '朱冠宇'),
              StaffTag(name: '邱鈺芝'),
            ],
            '12:00|二樓': [
              StaffTag(name: '鍾子葳', color: Color(0xFFFEF3C7)),
            ],
            '12:00|三樓': [StaffTag(name: '吳昌展')],
            '12:30|一樓': [StaffTag(name: '韋昌輝')],
            '13:00|一樓': [
              StaffTag(name: '鄧絜安', color: Color(0xFFFFEDD5)),
            ],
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
              StaffTag(name: '楊雅筑', roles: ['飯菜統籌'])
            ],
            '09:30|三樓': [],
            '10:30|一樓': [
              StaffTag(name: '張家豪', roles: ['領檯']),
              StaffTag(name: '王詩涵', roles: ['外帶']),
            ],
            '10:30|二樓': [StaffTag(name: '蔡明翰')],
            '10:30|三樓': [],
            '11:00|一樓': [
              StaffTag(name: '李姿穎', roles: ['開班巡檢'])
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

    final supervisors =
        SavedBranchSession.supervisorsForBranch(_selectedBranch);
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

  Future<void> _showChangePinDialog() async {
    final branch = SavedBranchSession.normalizeBranch(_selectedBranch);
    final currentPinCheckController = TextEditingController();
    final newPinController = TextEditingController();
    String? dialogError;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text('修改「$branch」PIN 碼'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320, maxHeight: 240),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: currentPinCheckController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '目前 PIN 碼',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: newPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '新 PIN 碼（至少 4 碼）',
                        errorText: dialogError,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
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
                  final expected = SavedBranchSession.pinForBranch(branch);
                  final currentEntered = currentPinCheckController.text.trim();
                  final nextPin = newPinController.text.trim();

                  if (currentEntered != expected) {
                    setDialogState(() => dialogError = '目前 PIN 碼不正確');
                    return;
                  }
                  if (nextPin.length < 4) {
                    setDialogState(() => dialogError = '新 PIN 碼至少需 4 碼');
                    return;
                  }

                  SavedBranchSession.setPinForBranch(branch, nextPin);
                  Navigator.pop(context, true);
                },
                child: const Text('更新 PIN'),
              ),
            ],
          );
        },
      ),
    );

    currentPinCheckController.dispose();
    newPinController.dispose();

    if (saved == true && mounted) {
      _pinController.clear();
      setState(() => _pinError = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已更新「$branch」的 PIN 碼')),
      );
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
    final branchSupervisors =
        SavedBranchSession.supervisorsForBranch(_selectedBranch);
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

          final branchField = DropdownButtonFormField<String>(
            key: ValueKey('branch-$_selectedBranch'),
            initialValue: _selectedBranch,
            menuMaxHeight: 240,
            decoration: const InputDecoration(
              labelText: '分店名稱',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: SavedBranchSession.supportedBranches
                .map(
                  (b) => DropdownMenuItem<String>(
                    value: b,
                    child: Text(b),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) _onBranchSelected(value);
            },
          );

          final operatorField = DropdownButtonFormField<String>(
            key: ValueKey('operator-$_selectedBranch-$currentOperator'),
            initialValue: currentOperator,
            menuMaxHeight: 240,
            decoration: const InputDecoration(
              labelText: '主管名稱',
              border: OutlineInputBorder(),
              isDense: true,
            ),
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
          );

          final pinField = TextField(
            controller: _pinController,
            obscureText: _obscurePin,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _enterBoard(),
            onChanged: (_) {
              if (_pinError != null) {
                setState(() => _pinError = null);
              }
            },
            decoration: InputDecoration(
              labelText: '請輸入PIN碼',
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: IconButton(
                tooltip: _obscurePin ? '顯示 PIN' : '隱藏 PIN',
                onPressed: () => setState(() => _obscurePin = !_obscurePin),
                icon: Icon(
                  _obscurePin ? Icons.visibility : Icons.visibility_off,
                  size: 18,
                ),
              ),
            ),
          );

          final changePinButton = OutlinedButton.icon(
            onPressed: _showChangePinDialog,
            icon: const Icon(Icons.lock_reset, size: 18),
            label: const Text('修改 PIN'),
          );

          final dateButton = OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month, size: 18),
            label: Text('班表日期：${formatDateWithWeekday(_selectedDate)}'),
          );

          final enterButton = FilledButton.icon(
            onPressed: _enterBoard,
            icon: const Icon(Icons.login, size: 18),
            label: const Text('進入排班白板'),
          );

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 16 + bottomInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    (constraints.maxHeight - 28).clamp(0, double.infinity),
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
                          children: [
                            const Text(
                              '場區快選：',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                            ...SavedBranchSession.departments.map((dept) {
                              final selected = _selectedDepartment == dept;
                              return ChoiceChip(
                                label: Text(dept),
                                selected: selected,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) {
                                  setState(() => _selectedDepartment = dept);
                                },
                              );
                            }),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (isCompact) ...[
                          branchField,
                          const SizedBox(height: 10),
                          operatorField,
                        ] else
                          Row(
                            children: [
                              Expanded(child: branchField),
                              const SizedBox(width: 12),
                              Expanded(child: operatorField),
                            ],
                          ),
                        const SizedBox(height: 10),
                        if (isCompact) ...[
                          pinField,
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: changePinButton,
                          ),
                        ] else
                          Row(
                            children: [
                              Expanded(child: pinField),
                              const SizedBox(width: 8),
                              changePinButton,
                            ],
                          ),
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
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          title: const Text(
                            '記住分店設定（分店名稱、主管名稱、班別模式與日期）',
                            style: TextStyle(fontSize: 12.5),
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
                        const SizedBox(height: 8),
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
    this.branchName = '探吉-北大',
    this.department = '內場',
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
  final ScrollController _horizontalScrollController = ScrollController();
  final TransformationController _zoomController = TransformationController();

  static const double _minZoom = 0.35;
  static const double _maxZoom = 1.6;
  double _zoomScale = 1.0;
  double _fitScale = 1.0;
  bool _didAutoFitWidth = false;
  double? _lastViewportWidth;
  bool _isScheduled = false;

  Timer? _autoScrollTimer;
  double _autoScrollVelocity = 0;

  late DateTime currentDate;
  late String dateLabel;
  late int lunchCount;
  late int nightCount;
  late String headerSlotTime;

  static const double _timeColWidth = 64;
  static const double _firstFloorColWidth = 220;
  static const double _floorSideColWidth = 96;
  static const double _sideColWidth = 72;
  static const Color _lineColor = Colors.black;
  static const double _thickLine = 2.5;
  static const double _thinLine = 1.0;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  bool _shouldKeepFullTemplate() {
    final normalizedBranch =
        SavedBranchSession.normalizeBranch(widget.branchName);
    final isFront = widget.department == '外場' ||
        (widget.department.isEmpty && widget.operatorName.contains('外場'));
    return normalizedBranch == '菜園旗艦店' && isFront;
  }

  @override
  void dispose() {
    _stopAutoScroll();
    _verticalScrollController.dispose();
    _horizontalScrollController.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  void _setZoom(double nextScale) {
    final clamped = nextScale.clamp(_minZoom, _maxZoom);
    _zoomController.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _zoomScale = clamped);
    if (clamped <= 1.0 && _horizontalScrollController.hasClients) {
      final pos = _horizontalScrollController.position;
      if (_horizontalScrollController.offset > pos.maxScrollExtent) {
        _horizontalScrollController.jumpTo(pos.maxScrollExtent);
      }
    }
  }

  void _applyFitScale(double availableWidth, double totalBoardWidth) {
    final target = (availableWidth / (totalBoardWidth + _thickLine * 2))
        .clamp(_minZoom, 1.0);
    _fitScale = target;
    _zoomScale = target;
    _zoomController.value = Matrix4.diagonal3Values(target, target, 1.0);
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
          if (snap.coverName != null && snap.coverName!.isNotEmpty) {
            leaveCoverNames[tag] = snap.coverName!;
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

  Color _roleBgColor(String role) =>
      _isHostRole(role) ? const Color(0xFFDC2626) : const Color(0xFFFEF9C3);

  Color _roleBorderColor(String role) =>
      _isHostRole(role) ? const Color(0xFF991B1B) : const Color(0xFFCA8A04);

  Color _roleTextColor(String role) =>
      _isHostRole(role) ? Colors.white : Colors.black87;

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
            '「${restrictedRoles.join('、')}」只能在一樓區域，目前目標為「${_cellLabel(targetKey)}」（$contextDesc）。是否仍要保留？',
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
      final ratio =
          ((topThreshold - globalPosition.dy) / edgeZone).clamp(0.15, 1.0);
      nextVelocity = -14 * ratio;
    } else if (globalPosition.dy > bottomThreshold) {
      final ratio =
          ((globalPosition.dy - bottomThreshold) / edgeZone).clamp(0.15, 1.0);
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
          (_verticalScrollController.offset + _autoScrollVelocity * 0.6)
              .clamp(pos.minScrollExtent, pos.maxScrollExtent);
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

  void _resetAllToLeave() {
    final collected = <StaffTag>[];
    for (final list in board.values) {
      for (final staff in list) {
        if (!collected.any((existing) => identical(existing, staff))) {
          staff.roles.clear();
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

    leaveCoverNames.clear();
    board.clear();
    timeSlots
      ..clear()
      ..add('09:30');

    board['HEADER|一樓'] = [];
    board['09:30|一樓'] = [];
    board['09:30|二樓'] = [];
    board['09:30|三樓'] = [];
    board['LOGISTICS'] = [];
    board['LEAVE'] = collected;
  }

  Future<void> _confirmResetToLeave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('確認重設班表？'),
        content: const Text(
          '這會將全部人員依指定順序移至休假區、清除所有崗位與代班名稱，且時間只保留 09:30。',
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
        headerSlotTime = '';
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
      }
      _saveCurrentDay();
    });
  }

  Future<void> _editLeaveCoverName(StaffTag staff) async {
    final controller =
        TextEditingController(text: leaveCoverNames[staff] ?? '');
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

    if (result == '__CLEAR__') {
      setState(() {
        leaveCoverNames.remove(staff);
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      final name = controller.text.trim();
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
    final controller = TextEditingController(text: headerSlotTime);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('編輯一樓表頭時間標籤'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 240,
            child: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '時間標籤',
                hintText: '例如：06:30（留空可隱藏）',
                border: OutlineInputBorder(),
                isDense: true,
              ),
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
            onPressed: () => Navigator.pop(context, '__SAVE__'),
            child: const Text('儲存'),
          ),
        ],
      ),
    );

    if (result == '__CLEAR__') {
      setState(() {
        headerSlotTime = '';
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      setState(() {
        headerSlotTime = controller.text.trim();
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

    if (result == '__CLEAR__') {
      setState(() {
        lunchCount = 0;
        nightCount = 0;
        _saveCurrentDay();
      });
    } else if (result == '__SAVE__') {
      final parsedLunch = int.tryParse(lunchController.text.trim());
      final parsedNight = int.tryParse(nightController.text.trim());
      setState(() {
        if (parsedLunch != null && parsedLunch >= 0) lunchCount = parsedLunch;
        if (parsedNight != null && parsedNight >= 0) nightCount = parsedNight;
        _saveCurrentDay();
      });
    }
  }

  Future<void> _editOrAddTimeSlot(int index) async {
    final currentTime = timeSlots[index];
    final editController = TextEditingController(text: currentTime);
    final newSlotController = TextEditingController();

    final action = await showDialog<({String type, String value})>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('管理時段（$currentTime）'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '修改目前時段：',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: editController,
                        decoration: const InputDecoration(
                          hintText: '例如：09:45',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final v = editController.text.trim();
                        if (v.isEmpty) return;
                        Navigator.pop(context, (type: 'RENAME', value: v));
                      },
                      child: const Text('更新'),
                    ),
                  ],
                ),
                const Divider(height: 24),
                const Text(
                  '在下方新增時段：',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: newSlotController,
                        decoration: const InputDecoration(
                          hintText: '例如：13:30',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        final v = newSlotController.text.trim();
                        if (v.isEmpty) return;
                        Navigator.pop(context, (type: 'INSERT', value: v));
                      },
                      child: const Text('新增'),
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
      ),
    );

    if (action == null) return;

    setState(() {
      if (action.type == 'RENAME') {
        final nextTime = action.value;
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
        final nextTime = action.value;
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

    if (added == true) {
      final name = nameController.text.trim();
      final parsedRoles = roleController.text
          .split(RegExp(r'[,，、]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .take(4)
          .toList();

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
          StaffTag(
            name: name,
            roles: parsedRoles,
            color: selectedColor,
          ),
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
            title: Text(
              '設定「${staff.name}」的崗位（${tempRoles.length}/$maxRoles）',
            ),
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
                        return FilterChip(
                          label: Text(
                            r,
                            style: TextStyle(
                              fontSize: 12,
                              color: selected && isHost
                                  ? Colors.white
                                  : Colors.black87,
                              fontWeight:
                                  isHost ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                          selected: selected,
                          selectedColor:
                              isHost ? const Color(0xFFDC2626) : null,
                          checkmarkColor:
                              selected && isHost ? Colors.white : null,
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
          Tooltip(
            message: '點擊重設為適應寬度',
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => _setZoom(_fitScale),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Text(
                  '${(_zoomScale * 100).round()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
              ),
            ),
          ),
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
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            double widthForZone(String zone) =>
                zone == '一樓' ? _firstFloorColWidth : _floorSideColWidth;

            final totalBoardWidth = _timeColWidth +
                zones.fold<double>(0, (sum, z) => sum + widthForZone(z)) +
                _sideColWidth * 2;

            final viewportWidth =
                (constraints.maxWidth - 12).clamp(260.0, double.infinity);
            final viewportHeight =
                (constraints.maxHeight - 12).clamp(260.0, double.infinity);

            final widthChanged = _lastViewportWidth == null ||
                (_lastViewportWidth! - viewportWidth).abs() > 1.0;

            if (!_didAutoFitWidth || widthChanged) {
              _didAutoFitWidth = true;
              _lastViewportWidth = viewportWidth;
              final computedFit =
                  (viewportWidth / (totalBoardWidth + _thickLine * 2))
                      .clamp(_minZoom, 1.0);
              _fitScale = computedFit;
              _zoomScale = computedFit;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                _applyFitScale(viewportWidth, totalBoardWidth);
                setState(() {});
              });
            }

            final bool isZoomedIn = _zoomScale > 1.005;
            final double scrollViewportWidth =
                isZoomedIn ? (viewportWidth / _zoomScale) : viewportWidth;
            final double boardHeight = viewportHeight / _zoomScale;

            return InteractiveViewer(
              transformationController: _zoomController,
              minScale: _minZoom,
              maxScale: _maxZoom,
              panEnabled: false,
              scaleEnabled: true,
              constrained: false,
              onInteractionEnd: (details) {
                final next = _zoomController.value
                    .getMaxScaleOnAxis()
                    .clamp(_minZoom, _maxZoom);
                if ((next - _zoomScale).abs() > 0.005) {
                  setState(() => _zoomScale = next);
                }
              },
              child: SizedBox(
                width: scrollViewportWidth,
                height: boardHeight,
                child: SingleChildScrollView(
                  controller: _horizontalScrollController,
                  scrollDirection: Axis.horizontal,
                  physics: isZoomedIn
                      ? const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        )
                      : const ClampingScrollPhysics(),
                  child: SizedBox(
                    width: totalBoardWidth + _thickLine * 2,
                    height: boardHeight,
                    child: Container(
                      decoration: BoxDecoration(
                        border:
                            Border.all(color: _lineColor, width: _thickLine),
                      ),
                      child: Column(
                        children: [
                          Container(
                            height: 46,
                            decoration: const BoxDecoration(
                              color: Color(0xFFF8FAFC),
                              border: Border(
                                bottom: BorderSide(
                                  color: _lineColor,
                                  width: _thickLine,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                _headerCell('時間', width: _timeColWidth),
                                ...zones.map(
                                  (z) => z == '一樓'
                                      ? _floorHeaderWithSlot(
                                          width: widthForZone(z),
                                        )
                                      : _headerCell(z, width: widthForZone(z)),
                                ),
                                _headerCell('後勤', width: _sideColWidth),
                                _headerCell(
                                  '休假',
                                  width: _sideColWidth,
                                  showRightBorder: false,
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              controller: _verticalScrollController,
                              physics: const ClampingScrollPhysics(),
                              child: IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Column(
                                      children: timeSlots
                                          .asMap()
                                          .entries
                                          .map((entry) {
                                        final idx = entry.key;
                                        final t = entry.value;
                                        final isLastRow =
                                            idx == timeSlots.length - 1;
                                        return IntrinsicHeight(
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Container(
                                                width: _timeColWidth,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  vertical: 6,
                                                  horizontal: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFF8FAFC),
                                                  border: Border(
                                                    right: const BorderSide(
                                                      color: _lineColor,
                                                      width: _thickLine,
                                                    ),
                                                    bottom: isLastRow
                                                        ? BorderSide.none
                                                        : const BorderSide(
                                                            color: _lineColor,
                                                            width: _thinLine,
                                                          ),
                                                  ),
                                                ),
                                                child: Center(
                                                  child: _timeMagnet(idx, t),
                                                ),
                                              ),
                                              ...zones.map((z) {
                                                return SizedBox(
                                                  width: widthForZone(z),
                                                  child: _cell(
                                                    '$t|$z',
                                                    minH: 64,
                                                    showRightBorder: true,
                                                    rightWidth: _thickLine,
                                                    showBottomBorder:
                                                        !isLastRow,
                                                    bottomWidth: _thinLine,
                                                  ),
                                                );
                                              }),
                                            ],
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                    SizedBox(
                                      width: _sideColWidth,
                                      child: _cell(
                                        'LOGISTICS',
                                        minH: 200,
                                        showRightBorder: true,
                                        rightWidth: _thickLine,
                                        showBottomBorder: false,
                                      ),
                                    ),
                                    SizedBox(
                                      width: _sideColWidth,
                                      child: _cell(
                                        'LEAVE',
                                        minH: 200,
                                        showRightBorder: false,
                                        showBottomBorder: false,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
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
      ),
    );
  }

  Widget _floorHeaderWithSlot({required double width}) {
    final headerStaff = board['HEADER|一樓'] ?? const <StaffTag>[];

    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: const BoxDecoration(
          border: Border(
            right: BorderSide(color: _lineColor, width: _thickLine),
          ),
        ),
        child: Row(
          children: [
            const Text(
              '一樓',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: DragTarget<DragPayload>(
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
                    borderRadius: BorderRadius.circular(4),
                    onTap: _assignHeaderSlotStaffDialog,
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: active ? const Color(0xFFE0F2FE) : Colors.white,
                        border: Border.all(
                          color:
                              active ? const Color(0xFF0284C7) : Colors.black38,
                          width: active ? 1.5 : 0.9,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Center(
                        child: Text(
                          headerStaff.isEmpty
                              ? '表頭槽'
                              : headerStaff.map((s) => s.name).join('、'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: headerStaff.isEmpty
                                ? Colors.black45
                                : Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: _editHeaderSlotTimeDialog,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: headerSlotTime.isEmpty
                      ? const Color(0xFFF1F5F9)
                      : const Color(0xFFFEF3C7),
                  border: Border.all(color: Colors.black38, width: 0.8),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  headerSlotTime.isEmpty ? '時間' : headerSlotTime,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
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
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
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

  Widget _cell(
    String cellKey, {
    required double minH,
    bool showRightBorder = true,
    double rightWidth = _thickLine,
    bool showBottomBorder = true,
    double bottomWidth = _thinLine,
  }) {
    final list = board[cellKey] ?? const <StaffTag>[];
    final isNarrowSide = cellKey == 'LEAVE' || cellKey == 'LOGISTICS';
    final isCentered =
        isNarrowSide || cellKey.endsWith('|二樓') || cellKey.endsWith('|三樓');

    return DragTarget<DragPayload>(
      key: ValueKey('target-$cellKey'),
      hitTestBehavior: HitTestBehavior.translucent,
      onWillAcceptWithDetails: (details) => details.data.fromKey != cellKey,
      onAcceptWithDetails: (details) {
        _moveStaff(details.data.staff, details.data.fromKey, cellKey);
      },
      builder: (context, candidate, _) {
        final active = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          width: double.infinity,
          height: double.infinity,
          constraints: BoxConstraints(minHeight: minH),
          padding: isNarrowSide
              ? const EdgeInsets.symmetric(horizontal: 2, vertical: 4)
              : const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFE0F2FE) : Colors.white,
            border: Border(
              right: showRightBorder
                  ? BorderSide(color: _lineColor, width: rightWidth)
                  : BorderSide.none,
              bottom: showBottomBorder
                  ? BorderSide(color: _lineColor, width: bottomWidth)
                  : BorderSide.none,
            ),
          ),
          child: Align(
            alignment: isCentered ? Alignment.topCenter : Alignment.topLeft,
            child: Wrap(
              alignment:
                  isCentered ? WrapAlignment.center : WrapAlignment.start,
              runAlignment: WrapAlignment.start,
              spacing: isNarrowSide ? 3 : 4,
              runSpacing: 4,
              children: list.map((s) => _draggableChip(s, cellKey)).toList(),
            ),
          ),
        );
      },
    );
  }

  Widget _draggableChip(StaffTag s, String cellKey) {
    return Draggable<DragPayload>(
      data: DragPayload(staff: s, fromKey: cellKey),
      onDragStarted: _stopAutoScroll,
      onDragUpdate: (details) => _updateAutoScroll(details.globalPosition),
      onDragEnd: (_) => _stopAutoScroll(),
      onDragCompleted: _stopAutoScroll,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(opacity: 0.9, child: _chip(s, cellKey)),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: _chip(s, cellKey)),
      child: _chip(s, cellKey),
    );
  }

  Widget _chip(StaffTag s, String cellKey) {
    final isLeave = cellKey == 'LEAVE';
    final isNarrowSide = isLeave || cellKey == 'LOGISTICS';
    final hideRole = isNarrowSide;
    final displayRoles = hideRole ? const <String>[] : s.roles.take(4).toList();
    final hasRole = displayRoles.isNotEmpty;
    final coverName = isLeave ? leaveCoverNames[s] : null;
    final hasCover = coverName != null && coverName.isNotEmpty;
    final hasViolation =
        !_isFirstFloorCell(cellKey) && s.roles.any(_isFirstFloorOnlyRole);

    final double chipMinWidth = isNarrowSide ? 44 : 48;
    final EdgeInsets namePadding = isNarrowSide
        ? const EdgeInsets.symmetric(horizontal: 4, vertical: 2)
        : const EdgeInsets.symmetric(horizontal: 6, vertical: 3);
    final double nameFontSize = isNarrowSide ? 11 : 12;
    final double coverFontSize = isNarrowSide ? 9.5 : 10;

    final chipColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...displayRoles.asMap().entries.map((entry) {
          final isTop = entry.key == 0;
          final role = entry.value;
          final borderColor = _roleBorderColor(role);
          return Container(
            constraints: BoxConstraints(minWidth: chipMinWidth),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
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
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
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
            constraints: BoxConstraints(minWidth: chipMinWidth),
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
            constraints: BoxConstraints(minWidth: chipMinWidth),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2FE),
              border: Border.all(color: const Color(0xFF0284C7), width: 0.8),
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(3)),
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
          boxShadow: const [
            BoxShadow(
              color: Color(0x40DC2626),
              blurRadius: 4,
            ),
          ],
        ),
        child: chipColumn,
      ),
    );
  }
}
