import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(MaterialApp(
    title: 'Daily Habit Tracker',
    themeMode: ThemeMode.system,
    theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Color(0xFF6366F1))),
    darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
            seedColor: Color(0xFF6366F1), brightness: Brightness.dark)),
    home: LoginScreen(),
    debugShowCheckedModeBanner: false,
  ));
}

// ========== EXACT JAVA MODELS [file:83][file:67] ==========
enum Frequency { DAILY, WEEKLY, MONTHLY }

enum OngoingStatus { NOT_STARTED, IN_PROGRESS, COMPLETED }

class User {
  final String id;
  final String email;
  User({required this.id, required this.email});
}

class Habit {
  final String id;
  final String userId;
  final String name;
  final Frequency frequency;
  final int target;
  double progress; // 0.0 - 100.0

  Habit({
    required this.id,
    required this.userId,
    required this.name,
    required this.frequency,
    required this.target,
    this.progress = 0.0,
  });

  String get frequencyName => frequency.toString().split('.').last;
  double get increment => target > 0 ? (100.0 / target) : 100.0;
  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'name': name,
        'frequency': frequency.toString().split('.').last,
        'target': target,
        'progress': progress,
      };

  static Habit fromJson(Map<String, dynamic> j) => Habit(
        id: j['id'] as String,
        userId: j['userId'] as String,
        name: j['name'] as String,
        frequency: Frequency.values.firstWhere(
            (f) => f.toString().split('.').last == (j['frequency'] as String)),
        target: (j['target'] as num).toInt(),
        progress: (j['progress'] as num).toDouble(),
      );
}

class OngoingHabit {
  final String id;
  final String habitId;
  final String userId;
  final DateTime startDate; // local date (time ignored)
  OngoingStatus status;
  int counter;

  OngoingHabit({
    required this.id,
    required this.habitId,
    required this.userId,
    required this.startDate,
    this.status = OngoingStatus.NOT_STARTED,
    this.counter = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'habitId': habitId,
        'userId': userId,
        'startDate': startDate.toIso8601String(),
        'status': status.toString().split('.').last,
        'counter': counter,
      };

  static OngoingHabit fromJson(Map<String, dynamic> j) => OngoingHabit(
        id: j['id'] as String,
        habitId: j['habitId'] as String,
        userId: j['userId'] as String,
        startDate: DateTime.parse(j['startDate'] as String),
        status: OngoingStatus.values.firstWhere(
            (s) => s.toString().split('.').last == (j['status'] as String)),
        counter: (j['counter'] as num).toInt(),
      );
}

// ========== APP STATE (service-like logic) ==========
class AppState {
  // Single demo user for the app UI
  final User currentUser = User(id: 'u1', email: 'demo@demo.com');

  List<User> users = [];
  List<Habit> habits = [];
  List<OngoingHabit> ongoing = [];

  AppState() {
    users.add(currentUser);
  }

  Future<void> loadHabits() async {
    // Try to load persisted state first
    final prefs = await SharedPreferences.getInstance();
    final habJson = prefs.getStringList('habits');
    final ogJson = prefs.getStringList('ongoing');
    if (habJson != null && ogJson != null) {
      habits = habJson
          .map((s) => Habit.fromJson(json.decode(s) as Map<String, dynamic>))
          .toList();
      ongoing = ogJson
          .map((s) =>
              OngoingHabit.fromJson(json.decode(s) as Map<String, dynamic>))
          .toList();
      return;
    }

    // Initialize demo data if no persisted state
    habits = [
      Habit(
          id: '1',
          userId: currentUser.id,
          name: 'Gym Workout',
          frequency: Frequency.DAILY,
          target: 5,
          progress: 60.0),
      Habit(
          id: '2',
          userId: currentUser.id,
          name: 'Read Book',
          frequency: Frequency.WEEKLY,
          target: 7,
          progress: 40.0),
      Habit(
          id: '3',
          userId: currentUser.id,
          name: 'Drink Water',
          frequency: Frequency.DAILY,
          target: 8,
          progress: 80.0),
    ];

    // Ensure there is an OngoingHabit for today per habit
    final today = _localDate(DateTime.now());
    for (final h in habits) {
      _ensureOngoingForDate(h, today);
    }
    await _saveState();
  }

  // Validate user exists, create habit, auto-create today's ongoing habit
  Future<Habit> createHabit(
      String userId, String name, Frequency frequency, int target) async {
    final userExists = users.any((u) => u.id == userId);
    if (!userExists) throw Exception('User not found');

    final newHabit = Habit(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      name: name,
      frequency: frequency,
      target: target,
      progress: 0.0,
    );
    habits.add(newHabit);

    // Auto-create an ongoing habit for the current period (today)
    _ensureOngoingForDate(newHabit, _localDate(DateTime.now()));

    await _saveState();
    return newHabit;
  }

  // Update habit fields and re-calc progress from today's ongoing if present
  Future<void> updateHabit(String habitId,
      {String? name, Frequency? frequency, int? target}) async {
    final hIndex = habits.indexWhere((h) => h.id == habitId);
    if (hIndex == -1) throw Exception('Habit not found');
    final old = habits[hIndex];
    final updated = Habit(
      id: old.id,
      userId: old.userId,
      name: name ?? old.name,
      frequency: frequency ?? old.frequency,
      target: target ?? old.target,
      progress: old.progress,
    );
    habits[hIndex] = updated;

    // Recalculate progress based on today's ongoing if exists
    final og = getTodaysOngoing(updated.userId, updated.id);
    if (og != null) {
      updated.progress =
          ((og.counter / updated.target) * 100.0).clamp(0.0, 100.0);
    }

    await _saveState();
  }

  // Delete habit and its ongoing entries
  Future<void> deleteHabit(String habitId) async {
    habits.removeWhere((h) => h.id == habitId);
    ongoing.removeWhere((o) => o.habitId == habitId);
    await _saveState();
  }

  // Find ongoing by user + ongoingId and increment counter
  void checkOffHabit(String userId, String ongoingId, int increment) {
    final o =
        ongoing.where((x) => x.id == ongoingId && x.userId == userId).toList();
    if (o.isEmpty) throw Exception('OngoingHabit not found');
    final og = o.first;

    og.counter += increment;

    final habit = habits.firstWhere((h) => h.id == og.habitId);

    // Update status
    if (og.counter >= habit.target) {
      og.status = OngoingStatus.COMPLETED;
    } else if (og.counter > 0) {
      og.status = OngoingStatus.IN_PROGRESS;
    } else {
      og.status = OngoingStatus.NOT_STARTED;
    }

    // Update habit.progress based on this ongoing (progressPercentage)
    habit.progress = ((og.counter / habit.target) * 100.0).clamp(0.0, 100.0);
    _saveState();
  }

  // Helpers
  DateTime _localDate(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  // Ensure there is exactly one ongoing for the habit for the given local date
  void _ensureOngoingForDate(Habit habit, DateTime localDate) {
    final existing = ongoing
        .where((o) =>
            o.habitId == habit.id &&
            _localDate(o.startDate) == _localDate(localDate))
        .toList();
    if (existing.isNotEmpty) return;

    final newOngoing = OngoingHabit(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      habitId: habit.id,
      userId: habit.userId,
      startDate: _localDate(localDate),
      status: OngoingStatus.NOT_STARTED,
      counter: 0,
    );
    ongoing.add(newOngoing);
    _saveState();
  }

  // Get user's habits only
  List<Habit> getHabitsForUser(String userId) =>
      habits.where((h) => h.userId == userId).toList();

  // Get today's ongoing for a habit for a user
  OngoingHabit? getTodaysOngoing(String userId, String habitId) {
    final today = _localDate(DateTime.now());
    try {
      return ongoing.firstWhere((o) =>
          o.userId == userId &&
          o.habitId == habitId &&
          _localDate(o.startDate) == today);
    } catch (_) {
      return null;
    }
  }

  // Scheduler: create missing ongoing entries up to today according to frequency
  Future<void> runScheduler() async {
    final today = _localDate(DateTime.now());
    for (final h in habits) {
      // find latest ongoing date for this habit
      final entries = ongoing.where((o) => o.habitId == h.id).toList();
      DateTime lastDate = entries.isEmpty
          ? _localDate(DateTime.now().subtract(Duration(days: 36500)))
          : _localDate(entries
              .map((e) => e.startDate)
              .reduce((a, b) => a.isAfter(b) ? a : b));

      // generate next dates based on frequency until today
      DateTime cursor = lastDate;
      if (_localDate(cursor) == today) continue;
      while (_nextPeriodStart(cursor, h.frequency).isBefore(today) ||
          _nextPeriodStart(cursor, h.frequency) == today) {
        cursor = _nextPeriodStart(cursor, h.frequency);
        _ensureOngoingForDate(h, cursor);
      }
    }
    await _saveState();
  }

  DateTime _nextPeriodStart(DateTime date, Frequency freq) {
    switch (freq) {
      case Frequency.DAILY:
        return _localDate(date.add(Duration(days: 1)));
      case Frequency.WEEKLY:
        return _localDate(date.add(Duration(days: 7)));
      case Frequency.MONTHLY:
        final nextMonth = DateTime(date.year, date.month + 1, date.day);
        return _localDate(nextMonth);
    }
  }

  Future<void> _saveState() async {
    final prefs = await SharedPreferences.getInstance();
    final habJson = habits.map((h) => json.encode(h.toJson())).toList();
    final ogJson = ongoing.map((o) => json.encode(o.toJson())).toList();
    await prefs.setStringList('habits', habJson);
    await prefs.setStringList('ongoing', ogJson);
  }
}

// ========== LOGIN ==========
class LoginScreen extends StatefulWidget {
  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController(text: 'demo@demo.com');
  final _passwordController = TextEditingController(text: '12345678');
  bool isLoading = false;

  void _login() async {
    setState(() => isLoading = true);
    await Future.delayed(Duration(seconds: 1));
    setState(() => isLoading = false);
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient:
              LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
        ),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.track_changes, size: 100, color: Colors.white),
                SizedBox(height: 24),
                Text('Daily Habit Tracker',
                    style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
                SizedBox(height: 48),
                Container(
                  padding: EdgeInsets.all(24),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(color: Colors.black26, blurRadius: 20)
                      ]),
                  child: Column(children: [
                    TextField(
                        controller: _emailController,
                        decoration: InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.email),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12))),
                        keyboardType: TextInputType.emailAddress),
                    SizedBox(height: 16),
                    TextField(
                        controller: _passwordController,
                        decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: Icon(Icons.lock),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12))),
                        obscureText: true),
                    SizedBox(height: 24),
                    SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton(
                            onPressed: isLoading ? null : _login,
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Color(0xFF6366F1),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12))),
                            child: isLoading
                                ? CircularProgressIndicator(color: Colors.white)
                                : Text('Login',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white)))),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ========== HOME SCREEN ==========
class HomeScreen extends StatefulWidget {
  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final AppState appState = AppState();
  Frequency selectedFrequency = Frequency.DAILY;

  @override
  void initState() {
    super.initState();
    _initAsync();
  }

  void _initAsync() async {
    await appState.loadHabits();
    await appState.runScheduler();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text('My Habits (${appState.habits.length})'),
          elevation: 0,
          actions: [
            IconButton(
                icon: Icon(Icons.refresh), onPressed: () => setState(() {}))
          ]),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.delayed(Duration(milliseconds: 800));
          setState(() {});
        },
        child: ListView.builder(
          padding: EdgeInsets.all(16),
          itemCount: appState.habits.length,
          itemBuilder: (context, index) {
            final habit = appState.habits[index];
            return Card(
              margin: EdgeInsets.only(bottom: 16),
              elevation: 8,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: ListTile(
                contentPadding: EdgeInsets.all(20),
                leading: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                      color: Color(0xFF6366F1).withOpacity(0.1),
                      shape: BoxShape.circle),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('${habit.progress.toStringAsFixed(0)}%',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF6366F1))),
                        Text(habit.frequencyName[0],
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ]),
                ),
                title: Text(habit.name,
                    style: Theme.of(context).textTheme.titleMedium),
                subtitle:
                    Text('${habit.frequencyName} • Target: ${habit.target}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: Icon(Icons.check_circle, color: Colors.green),
                      onPressed: () {
                        // Find today's ongoing for this habit and current user
                        final og = appState.getTodaysOngoing(
                            appState.currentUser.id, habit.id);
                        if (og == null) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('No ongoing entry for today')));
                          return;
                        }
                        try {
                          appState.checkOffHabit(
                              appState.currentUser.id, og.id, 1);
                          setState(() {});
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  '✅ ${habit.name} +1 (now ${og.counter}/${habit.target})')));
                        } catch (e) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('Error: ${e.toString()}')));
                        }
                      }),
                  IconButton(
                      icon: Icon(Icons.edit, color: Colors.blueGrey),
                      onPressed: () => _showEditHabitDialog(context, habit)),
                  IconButton(
                      icon: Icon(Icons.delete, color: Colors.redAccent),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                                  title: Text('Delete Habit'),
                                  content: Text(
                                      'Are you sure you want to delete "${habit.name}"? This will remove its history.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: Text('Cancel')),
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: Text('Delete',
                                            style:
                                                TextStyle(color: Colors.red)))
                                  ],
                                ));
                        if (confirmed == true) {
                          await appState.deleteHabit(habit.id);
                          setState(() {});
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('Deleted "${habit.name}"')));
                        }
                      }),
                  Icon(Icons.arrow_forward_ios, size: 16),
                ]),
                onTap: () => _showHabitDetail(context, habit),
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showCreateHabitDialog(context),
        backgroundColor: Color(0xFF6366F1),
        child: Icon(Icons.add),
      ),
    );
  }

  void _showHabitDetail(BuildContext context, Habit habit) {
    showDialog(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(habit.name),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                LinearProgressIndicator(value: habit.progress / 100),
                SizedBox(height: 16),
                Text(
                    '${habit.progress.toStringAsFixed(1)}% (${habit.frequencyName})'),
                Text(
                    'Target: ${habit.target} • +${habit.increment.toStringAsFixed(1)}% per check'),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context), child: Text('OK'))
              ],
            ));
  }

  void _showCreateHabitDialog(BuildContext context) {
    final nameController = TextEditingController(text: 'Gym');
    final targetController = TextEditingController(text: '5');

    showDialog(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('New Habit'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: nameController,
                    decoration: InputDecoration(labelText: 'Habit Name')),
                TextField(
                    controller: targetController,
                    decoration: InputDecoration(labelText: 'Target'),
                    keyboardType: TextInputType.number),
                SizedBox(height: 16),
                DropdownButtonFormField<Frequency>(
                  value: selectedFrequency,
                  decoration: InputDecoration(
                      labelText: 'Frequency',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12))),
                  items: Frequency.values
                      .map((f) => DropdownMenuItem(
                          value: f, child: Text(f.toString().split('.').last)))
                      .toList(),
                  onChanged: (value) =>
                      setState(() => selectedFrequency = value!),
                ),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('Cancel')),
                ElevatedButton(
                    onPressed: () async {
                      final target = int.tryParse(targetController.text) ?? 1;
                      try {
                        await appState.createHabit(appState.currentUser.id,
                            nameController.text, selectedFrequency, target);
                        setState(() {});
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(
                                '✅ "${nameController.text}" created! ${selectedFrequency.name} ×$target')));
                      } catch (e) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: ${e.toString()}')));
                      }
                    },
                    child: Text('Create')),
              ],
            ));
  }

  void _showEditHabitDialog(BuildContext context, Habit habit) {
    final nameController = TextEditingController(text: habit.name);
    final targetController =
        TextEditingController(text: habit.target.toString());
    Frequency localFreq = habit.frequency;

    showDialog(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('Edit Habit'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: nameController,
                    decoration: InputDecoration(labelText: 'Habit Name')),
                TextField(
                    controller: targetController,
                    decoration: InputDecoration(labelText: 'Target'),
                    keyboardType: TextInputType.number),
                SizedBox(height: 16),
                DropdownButtonFormField<Frequency>(
                  value: localFreq,
                  decoration: InputDecoration(
                      labelText: 'Frequency',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12))),
                  items: Frequency.values
                      .map((f) => DropdownMenuItem(
                          value: f, child: Text(f.toString().split('.').last)))
                      .toList(),
                  onChanged: (value) => localFreq = value!,
                ),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('Cancel')),
                ElevatedButton(
                    onPressed: () async {
                      final target =
                          int.tryParse(targetController.text) ?? habit.target;
                      try {
                        await appState.updateHabit(habit.id,
                            name: nameController.text,
                            frequency: localFreq,
                            target: target);
                        setState(() {});
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('Updated "${nameController.text}"')));
                      } catch (e) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: ${e.toString()}')));
                      }
                    },
                    child: Text('Save')),
              ],
            ));
  }
}
