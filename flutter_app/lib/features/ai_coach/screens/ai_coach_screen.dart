import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/financial_snapshot_service.dart';
import '../../../core/services/ai_quota_manager.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/utils/formatters.dart';
import '../../workspace/providers/workspace_provider.dart';
import '../../workspace_v2/providers/permissions_provider.dart';
import '../../workspace_v2/utils/rbac_helper.dart';
import '../../premium/open_paywall.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import '../../../core/services/connectivity_service.dart';

class AICoachScreen extends ConsumerStatefulWidget {
  const AICoachScreen({super.key});

  @override
  ConsumerState<AICoachScreen> createState() => _AICoachScreenState();
}

class _AICoachScreenState extends ConsumerState<AICoachScreen> {
  final _messageController = TextEditingController();
  final _messages = <_ChatMessage>[];
  final _scrollController = ScrollController();
  bool _showScrollToBottom = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  DocumentSnapshot? _lastDocument;
  List<String> _dynamicSuggestions = [];
  bool _isTtsEnabled = false;
  bool _handledExtras = false;
  
  // Voice & TTS
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _isListening = false;
  String _lastWords = '';
  String? _playingMessageId;

  @override
  void initState() {
    super.initState();
    _initTts();
    _loadUserPreferences();
    _generateDynamicSuggestions();
    _scrollController.addListener(_scrollListener);
  }

  void _scrollListener() {
    // Show/hide scroll to bottom button
    final isAtBottom = _scrollController.offset <= 100;
    if (isAtBottom != !_showScrollToBottom) {
      setState(() => _showScrollToBottom = !isAtBottom);
    }

    // With reverse: true, the top of history is at maxScrollExtent
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200 && 
        _hasMore && !_loadingMore && !_loading) {
      _loadChatHistory(loadMore: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_handledExtras) {
      _handledExtras = true;
      final extra = GoRouterState.of(context).extra as Map<String, dynamic>?;
      if (extra != null) {
        final question = extra['question'] as String?;
        if (question != null && question.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _messageController.text = question;
            if (question.isNotEmpty) _sendMessage();
          });
          return; // skip history load — will start fresh
        }
      }
      // No extras: load historical chat
      _loadChatHistory();
    }
  }

  Future<void> _loadUserPreferences() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    
    try {
      DocumentSnapshot<Map<String, dynamic>> doc;
      try {
        doc = await ref.read(firestoreServiceProvider).userDoc(user.uid).get();
      } on FirebaseException catch (e) {
        if (e.code == 'unavailable') {
          doc = await ref.read(firestoreServiceProvider).userDoc(user.uid).get(const GetOptions(source: Source.cache));
        } else {
          rethrow;
        }
      }
      if (mounted) {
        setState(() {
          _isTtsEnabled = doc.data()?['ttsEnabled'] as bool? ?? false;
        });
      }
    } on FirebaseException catch (e) {
      debugPrint('[AICoach] Preferences load FirebaseException (handled): ${e.code}');
    } catch (e) {
      debugPrint('[AICoach] Preferences load error (handled): $e');
    }
  }

  Future<void> _generateDynamicSuggestions() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
    final firestore = ref.read(firestoreServiceProvider);

    try {
      // Fetch some context to make suggestions dynamic
      final txs = await firestore.transactions.where('userId', isEqualTo: workspaceId).limit(10).get();
      final goals = await firestore.userGoals(workspaceId).limit(5).get();
      
      if (!mounted) return;

      setState(() {
        _dynamicSuggestions = [
          'How can I save more this month?',
          'Analyze my top spending categories',
        ];

        if (goals.docs.isNotEmpty) {
          final Map<String, dynamic> goalData = (goals.docs.first.data() as Map<String, dynamic>?) ?? {};
          final goalName = goalData['name'];
          if (goalName != null) {
            _dynamicSuggestions.add('How can I reach my "$goalName" goal faster?');
          }
        }

        if (txs.docs.isNotEmpty) {
          _dynamicSuggestions.add('Show me a summary of my last 5 transactions');
        } else {
          _dynamicSuggestions.add('How do I start tracking my expenses?');
        }
      });
    } on FirebaseException catch (e) {
      debugPrint('[AICoach] Suggestions load FirebaseException (handled): ${e.code}');
      if (mounted) {
        setState(() {
          _dynamicSuggestions = [
            'How can I save more this month?',
            'Analyze my top spending categories',
          ];
        });
      }
    } catch (e) {
      debugPrint('[AICoach] Dynamic suggestions error: $e');
      if (mounted) {
        setState(() {
          _dynamicSuggestions = [
            'How can I save more this month?',
            'Analyze my top spending categories',
          ];
        });
      }
    }
  }

  // ── Chat History (30-day persistence) ──────────────────────────────────

  /// Loads the last 30 days of messages from Firestore and cleans up older ones.
  Future<void> _loadChatHistory({bool loadMore = false}) async {
    if (loadMore && (!_hasMore || _loadingMore)) return;

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    if (loadMore) {
      setState(() => _loadingMore = true);
    }

    final cutoff = DateTime.now().subtract(const Duration(days: 30));

    try {
      var query = FirebaseFirestore.instance
          .collection('workspaces')
          .doc(workspaceId)
          .collection('ai_chats')
          .where('timestamp', isGreaterThan: Timestamp.fromDate(cutoff))
          .orderBy('timestamp', descending: true)
          .limit(15);

      if (loadMore && _lastDocument != null) {
        query = query.startAfterDocument(_lastDocument!);
      }

      final snapshot = await query.get();

      if (!mounted) return;
      if (snapshot.docs.isNotEmpty) {
        _lastDocument = snapshot.docs.last;
        _hasMore = snapshot.docs.length == 15;

        // Load existing feedback for assistant messages
        final assistantIds = snapshot.docs
            .where((doc) => doc.data()['role'] == 'assistant')
            .map((doc) => doc.id)
            .toList();
        
        Map<String, bool> feedbackMap = {};
        if (assistantIds.isNotEmpty) {
          for (var i = 0; i < assistantIds.length; i += 10) {
            final batch = assistantIds.sublist(i, i + 10 > assistantIds.length ? assistantIds.length : i + 10);
            final feedbackSnap = await FirebaseFirestore.instance
                .collection('ai_feedback')
                .where('userId', isEqualTo: user.uid)
                .where('messageId', whereIn: batch)
                .get();
            for (final doc in feedbackSnap.docs) {
              feedbackMap[doc.data()['messageId'] as String] = doc.data()['positive'] as bool;
            }
          }
        }

        final newMessages = snapshot.docs.map((doc) {
          final data = doc.data();
          final role = data['role'] as String? ?? 'user';
          final ts = data['timestamp'] as Timestamp?;
          return _ChatMessage(
            role: role,
            text: data['text'] as String? ?? '',
            id: doc.id,
            feedback: role == 'assistant' ? feedbackMap[doc.id] : null,
            timestamp: ts?.toDate(),
          );
        }).where((m) => m.text.isNotEmpty).toList();

        setState(() {
          if (loadMore) {
            _messages.addAll(newMessages);
          } else if (!_loading) {
            // Only clear when no in-progress messages exist
            _messages.clear();
            _messages.addAll(newMessages);
          }
        });

        // Sync local quota with user messages sent today so historical activity is never wiped to zero
        final now = DateTime.now();
        final todayMsgs = _messages
            .where((m) =>
                m.role == 'user' &&
                m.timestamp != null &&
                m.timestamp!.year == now.year &&
                m.timestamp!.month == now.month &&
                m.timestamp!.day == now.day)
            .length;
        if (todayMsgs > 0) {
          ref.read(aiLocalUsageProvider.notifier).forceCount(todayMsgs);
        }
      } else {
        setState(() => _hasMore = false);
      }
    } catch (e) {
      debugPrint('Chat history load error: $e');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }

    if (!loadMore) _cleanupOldMessages(user.uid, cutoff);
  }

  /// Saves a single message to Firestore and returns the document ID.
  Future<String?> _saveMessage(String userId, String role, String text) async {
    try {
      final workspaceId = ref.read(activeWorkspaceProvider) ?? userId;
      final docRef = await FirebaseFirestore.instance
          .collection('workspaces')
          .doc(workspaceId)
          .collection('ai_chats')
          .add({
        'role': role,
        'text': text,
        'timestamp': FieldValue.serverTimestamp(),
      });
      return docRef.id;
    } catch (e) {
      debugPrint('Message save error: $e');
      return null;
    }
  }

  void _cleanupOldMessages(String userId, DateTime cutoff) async {
    try {
      final workspaceId = ref.read(activeWorkspaceProvider) ?? userId;
      final old = await FirebaseFirestore.instance
          .collection('workspaces')
          .doc(workspaceId)
          .collection('ai_chats')
          .where('timestamp', isLessThan: Timestamp.fromDate(cutoff))
          .limit(50)
          .get();

      if (old.docs.isEmpty) return;
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in old.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Chat cleanup error: $e');
    }
  }

  void _initTts() async {
    await _tts.setLanguage("en-US");
    await _tts.setPitch(1.0);

    // Load saved voice preference
    final prefs = await SharedPreferences.getInstance();
    final savedVoice = prefs.getString('tts_voice_name');
    if (savedVoice != null) {
      try {
        final voices = await _tts.getVoices;
        final match = voices.cast<Map<String, dynamic>>().firstWhere(
          (v) => v['name'] == savedVoice,
          orElse: () => <String, dynamic>{},
        );
        if (match.isNotEmpty) {
          await _tts.setVoice(match);
        }
      } catch (e) {
        debugPrint('TTS voice init error: $e');
      }
    }

    // Clear playing state when speech finishes
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _playingMessageId = null);
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _tts.stop();
    super.dispose();
  }

  /// Speech locale derived from the app language (works for both
  /// speech-to-text and text-to-speech).
  String get _voiceLocale {
    final lang = Localizations.localeOf(context).languageCode;
    switch (lang) {
      case 'hi': return 'hi-IN';
      case 'es': return 'es-ES';
      case 'fr': return 'fr-FR';
      case 'de': return 'de-DE';
      case 'pt': return 'pt-BR';
      default: return 'en-IN';
    }
  }

  Future<void> _speak(String text, {String? messageId}) async {
    if (messageId != null && _playingMessageId == messageId) {
      await _tts.stop();
      setState(() => _playingMessageId = null);
      return;
    }

    await _tts.stop();
    setState(() => _playingMessageId = messageId);
    String cleanText = text.replaceAll(RegExp(r'[#*_]'), '');
    await _tts.speak(cleanText);
  }

  void _listen() async {
    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;
    if (isOffline) {
      _showOfflineVoiceWarning();
      return;
    }

    if (!_isListening) {
      bool available = await _speech.initialize(
        onStatus: (val) => debugPrint('onStatus: $val'),
        onError: (val) => debugPrint('onError: $val'),
      );
      if (available) {
        setState(() => _isListening = true);

        final localeId = _voiceLocale;

        _speech.listen(
          onResult: (val) => setState(() {
            _messageController.text = val.recognizedWords;
            if (val.finalResult) {
              _isListening = false;
            }
          }),
          localeId: localeId,
        );
      }
    } else {
      setState(() => _isListening = false);
      _speech.stop();
    }
  }

  void _showQuotaExhaustedDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.orange.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIcons.lightning(PhosphorIconsStyle.fill), color: Colors.orange, size: 32),
            ),
            const SizedBox(height: 20),
            const Text(
              'Daily Limit Reached',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w900, fontSize: 22),
            ),
          ],
        ),
        content: const Text(
          'You have used all your free AI credits for today. Upgrade to Premium for higher limits and smarter insights!',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted, fontSize: 15, fontWeight: FontWeight.w500, height: 1.5),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        actions: [
          Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    openPaywall(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: const Text('Upgrade to Premium', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Maybe later', style: TextStyle(color: AppColors.textMuted.withOpacity(0.7), fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showOfflineVoiceWarning() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.warning.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIcons.cloudSlash(PhosphorIconsStyle.fill), color: AppColors.warning, size: 32),
            ),
            const SizedBox(height: 20),
            const Text(
              'Internet Required',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.w900, fontSize: 22),
            ),
          ],
        ),
        content: const Text(
          'AI features and Voice input require an internet connection to process and give you smart insights.\n\nYou can still track your transactions in the main dashboard while offline!',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted, fontSize: 15, fontWeight: FontWeight.w500, height: 1.5),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 0,
              ),
              child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  /// Compact financial snapshot, shared with the daily insight feature.
  Future<String> _buildFinancialSnapshot() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return '';
    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
    final config = await ref.read(geminiServiceProvider).getConfig();
    return ref.read(financialSnapshotServiceProvider).build(
          workspaceId,
          recentCount: config.contextTransactionCount,
        );
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final isOffline = ref.read(isOfflineProvider).valueOrNull ?? false;
    if (isOffline) {
      _showOfflineVoiceWarning(); // reusing the same logic/dialog for general offline AI block
      return;
    }

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    // Check client-side daily limit enforcement
    final nowCheck = DateTime.now();
    final localUsage = ref.read(aiLocalUsageProvider);
    final activeUserMsgsToday = _messages
        .where((m) =>
            m.role == 'user' &&
            m.timestamp != null &&
            m.timestamp!.year == nowCheck.year &&
            m.timestamp!.month == nowCheck.month &&
            m.timestamp!.day == nowCheck.day)
        .length;
    final userDoc = await ref.read(firestoreServiceProvider).userDoc(user.uid).get();
    final userData = userDoc.data() ?? {};
    final tier = userData['tier'] ?? 'free';
    final limit = (userData['aiDailyLimit'] as num?)?.toInt() ?? (tier == 'pro' ? 999 : tier == 'premium' ? 50 : 5);
    final serverCount = (userData['aiUsageCount'] as num?)?.toInt() ?? 0;
    final date = userData['lastAiUsageDate'] as String? ?? '';
    final todayCheck = nowCheck.toIso8601String().split('T')[0];
    final utcTodayCheck = nowCheck.toUtc().toIso8601String().split('T')[0];
    final istTodayCheck = nowCheck.toUtc().add(const Duration(hours: 5, minutes: 30)).toIso8601String().split('T')[0];
    final validServerCount = (date == todayCheck || date == utcTodayCheck || date == istTodayCheck) ? serverCount : 0;
    final currentUsage = max(activeUserMsgsToday, max(localUsage, validServerCount));

    if (tier != 'pro' && currentUsage >= limit) {
      _showQuotaExhaustedDialog();
      return;
    }

    final now = DateTime.now();

    setState(() {
      _messages.insert(0, _ChatMessage(role: 'user', text: text, timestamp: now));
      _messages.insert(0, _ChatMessage(role: 'assistant', text: '', timestamp: now));
      _loading = true;
    });
    _messageController.clear();

    try {
      // Persist user message asynchronously without blocking AI startup
      unawaited(_saveMessage(user.uid, 'user', text).then((userMsgId) {
        if (mounted && userMsgId != null) {
          setState(() {
            final idx = _messages.indexWhere((m) => m.role == 'user' && m.text == text && m.id == null);
            if (idx != -1) {
              _messages[idx] = _ChatMessage(role: 'user', text: text, id: userMsgId, timestamp: now);
            }
          });
        }
      }).catchError((_) {}));

      final contextData = await _buildFinancialSnapshot().timeout(
        const Duration(seconds: 4),
        onTimeout: () => '',
      );

      // Send the last few turns so follow-up questions work (skipping the empty placeholder at index 0)
      final history = _messages
          .skip(1)
          .where((m) => m.text.isNotEmpty)
          .toList()
          .reversed
          .take(6)
          .toList()
          .reversed
          .map((m) => {'role': m.role, 'text': m.text})
          .toList();

      final lang = Localizations.localeOf(context).languageCode;

      // Prepare TTS voice locale asynchronously
      unawaited(_tts.setLanguage(_voiceLocale).catchError((_) {}));

      // Stream response
      final stream = ref.read(geminiServiceProvider).getFinancialAdviceStream(
        user.uid,
        text,
        contextData,
        history: history,
        languageCode: lang,
      );

      bool recordedUsage = false;
      final responseBuffer = StringBuffer();
      await for (final chunk in stream) {
        responseBuffer.write(chunk);
        if (!recordedUsage &&
            !chunk.contains('Daily AI limit reached') &&
            !chunk.contains('having trouble')) {
          recordedUsage = true;
          unawaited(ref.read(aiLocalUsageProvider.notifier).recordUsage(user.uid));
          final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
          final todayStr = DateTime.now().toIso8601String().split('T')[0];
          unawaited(FirebaseFirestore.instance
              .collection('workspaces')
              .doc(workspaceId)
              .collection('ai_chats')
              .doc('daily_quota_$todayStr')
              .set({
                'count': FieldValue.increment(1),
                'date': todayStr,
                'userId': user.uid,
                'updatedAt': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true)));
        }
        if (mounted) {
          setState(() {
            _messages[0] = _ChatMessage(role: 'assistant', text: responseBuffer.toString(), timestamp: _messages[0].timestamp);
          });
        }
      }

      if (responseBuffer.isEmpty) {
        responseBuffer.write("I'm having trouble analyzing that right now. Please try asking again in a moment!");
        if (mounted) {
          setState(() {
            _messages[0] = _ChatMessage(role: 'assistant', text: responseBuffer.toString(), timestamp: _messages[0].timestamp);
          });
        }
      }

      final fullResponse = responseBuffer.toString();
      
      // Check for quota exhaustion message to show upgrade dialog
      if (fullResponse.contains('Daily AI limit reached')) {
        if (mounted) _showQuotaExhaustedDialog();
      } else if (!recordedUsage &&
                 fullResponse.trim().isNotEmpty &&
                 !fullResponse.contains('having trouble connecting') &&
                 !fullResponse.contains('having trouble processing')) {
        // Record quota usage locally immediately for real-time indicator updates
        await ref.read(aiLocalUsageProvider.notifier).recordUsage(user.uid);
        final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
        final todayStr = DateTime.now().toIso8601String().split('T')[0];
        unawaited(FirebaseFirestore.instance
            .collection('workspaces')
            .doc(workspaceId)
            .collection('ai_chats')
            .doc('daily_quota_$todayStr')
            .set({
              'count': FieldValue.increment(1),
              'date': todayStr,
              'userId': user.uid,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true)));
      }

      if (mounted) {
        setState(() => _loading = false);
        final assistantMsgId = await _saveMessage(user.uid, 'assistant', fullResponse);
        if (assistantMsgId != null) {
          setState(() {
            final idx = _messages.indexWhere((m) => m.role == 'assistant' && m.text == fullResponse && m.id == null);
            if (idx != -1) {
              _messages[idx] = _ChatMessage(role: 'assistant', text: fullResponse, id: assistantMsgId, timestamp: _messages[idx].timestamp);
            }
          });
        }
        if (_isTtsEnabled && assistantMsgId != null) {
          _speak(fullResponse, messageId: assistantMsgId);
        }
      }
    } catch (e) {
      if (mounted) {
        final errorText = 'Sorry, something went wrong. Please try again.';
        setState(() {
          if (_messages.isNotEmpty && _messages.first.role == 'assistant' && _messages.first.id == null) {
            _messages[0] = _ChatMessage(role: 'assistant', text: errorText, timestamp: DateTime.now());
          } else {
            _messages.insert(0, _ChatMessage(role: 'assistant', text: errorText, timestamp: DateTime.now()));
          }
          _loading = false;
        });
        final errorMsgId = await _saveMessage(user.uid, 'assistant', errorText);
        if (errorMsgId != null) {
          setState(() {
            final idx = _messages.indexWhere((m) => m.role == 'assistant' && m.text == errorText && m.id == null);
            if (idx != -1) {
              _messages[idx] = _ChatMessage(role: 'assistant', text: errorText, id: errorMsgId);
            }
          });
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Something went wrong.'),
            backgroundColor: AppColors.danger,
            action: SnackBarAction(
              label: 'Report',
              textColor: Colors.white,
              onPressed: () => _showReportDialog(e.toString()),
            ),
          ),
        );
      }
    }

    _scrollToBottom();
  }

  Future<void> _sendFeedback(String messageId, bool positive) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      await ref.read(geminiServiceProvider).logFeedback(
        userId: user.uid,
        messageId: messageId,
        positive: positive,
      );

      if (mounted) {
        setState(() {
          final index = _messages.indexWhere((m) => m.id == messageId);
          if (index != -1) {
            _messages[index] = _ChatMessage(
              role: _messages[index].role,
              text: _messages[index].text,
              id: _messages[index].id,
              feedback: positive,
            );
          }
        });
      }

      // Optional: show a bottom sheet to add a comment
      if (mounted) {
        _showFeedbackCommentSheet(messageId, positive);
      }
    } catch (e) {
      debugPrint('Feedback save error: $e');
    }
  }

  Future<void> _showFeedbackCommentSheet(String messageId, bool positive) async {
    final commentController = TextEditingController();

    final comment = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 24,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    positive ? PhosphorIcons.thumbsUp() : PhosphorIcons.thumbsDown(),
                    color: positive ? AppColors.primaryColor : Colors.red,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    positive ? 'Glad this was helpful!' : 'Sorry about that.',
                    style: const TextStyle(
                      color: AppColors.textMain,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: commentController,
                maxLines: 3,
                maxLength: 200,
                style: const TextStyle(color: AppColors.textMain, fontSize: 14),
                decoration: InputDecoration(
                  hintText: positive
                      ? 'What did you like? (optional)'
                      : 'What went wrong? (optional)',
                  hintStyle: TextStyle(color: AppColors.textMuted.withOpacity(0.6), fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  filled: true,
                  fillColor: AppColors.bgDeep.withOpacity(0.5),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, commentController.text.trim()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Submit', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (comment != null) {
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      
      try {
        await ref.read(geminiServiceProvider).logFeedback(
          userId: user.uid,
          messageId: messageId,
          positive: positive,
          feedbackText: comment,
        );
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(comment.isNotEmpty ? 'Thanks for your feedback!' : (positive ? 'Glad this was helpful!' : 'Feedback noted.')),
              backgroundColor: AppColors.success,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to save feedback.'), backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  Future<void> _showReportDialog(String errorDetails) async {
    final reportController = TextEditingController();

    final description = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Report a Problem', style: TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('What went wrong? Your report helps us improve.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 14)),
            const SizedBox(height: 16),
            TextField(
              controller: reportController,
              maxLines: 3,
              maxLength: 300,
              style: const TextStyle(color: AppColors.textMain, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Describe the issue (optional)',
                hintStyle: TextStyle(color: AppColors.textMuted.withOpacity(0.5), fontSize: 13),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                filled: true,
                fillColor: AppColors.bgDeep.withOpacity(0.5),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, reportController.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryColor),
            child: const Text('Send Report', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    if (description == null) return; // User cancelled

    // Log the report silently
    try {
      await FirebaseFirestore.instance.collection('user_reports').add({
        'userId': user.uid,
        'type': 'ai_error',
        'description': description,
        'errorDetails': errorDetails,
        'timestamp': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Report sent. Thank you!'),
            backgroundColor: AppColors.success,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      debugPrint('Report send error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to send report.'),
            backgroundColor: AppColors.danger,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (!mounted || !_scrollController.hasClients) return;
      // With reverse: true, index 0 (latest) is at offset 0.0
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        actions: [
          _buildUsageIndicator(),
        ],
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: _messages.isEmpty && !_loading
                        ? _buildWelcomeState()
                        : ListView.builder(
                            controller: _scrollController,
                            reverse: true,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                            itemCount: _messages.length + (_loadingMore ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index == _messages.length && _loadingMore) {
                                return const Center(child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator(strokeWidth: 2)));
                              }
                              return _buildMessageBubble(_messages[index]);
                            },
                          ),
                  ),
                  if (_messages.isNotEmpty) ...[
                    _buildQuickSuggestionsRow(),
                    const SizedBox(height: 8),
                  ],
                  _buildInputArea(isWeb),
                  Padding(
                    padding: EdgeInsets.only(bottom: isWeb ? 8 : 16, top: 4),
                    child: Text(
                      'AI can make mistakes, so double-check it',
                      style: TextStyle(
                        color: AppColors.textMuted.withOpacity(0.3),
                        fontSize: 10,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
              if (_showScrollToBottom)
                Positioned(
                  bottom: 90,
                  right: 20,
                  child: FloatingActionButton.small(
                    onPressed: _scrollToBottom,
                    backgroundColor: AppColors.primaryColor,
                    child: Icon(PhosphorIcons.arrowDown(), color: Colors.white, size: 20),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUsageIndicator() {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const SizedBox.shrink();

    final localCount = ref.watch(aiLocalUsageProvider);
    final now = DateTime.now();

    // Directly count today's user messages from active chat history so count can never be wiped to 0
    final activeUserMsgsToday = _messages
        .where((m) =>
            m.role == 'user' &&
            m.timestamp != null &&
            m.timestamp!.year == now.year &&
            m.timestamp!.month == now.month &&
            m.timestamp!.day == now.day)
        .length;

    return StreamBuilder<DocumentSnapshot>(
      stream: ref.read(firestoreServiceProvider).userDoc(user.uid).snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() as Map<String, dynamic>? ?? {};
        final tier = data['tier'] ?? 'free';
        final serverCount = (data['aiUsageCount'] as num?)?.toInt() ?? 0;
        final date = data['lastAiUsageDate'] as String? ?? '';
        
        final today = now.toIso8601String().split('T')[0];
        final utcToday = now.toUtc().toIso8601String().split('T')[0];
        final istToday = now.toUtc().add(const Duration(hours: 5, minutes: 30)).toIso8601String().split('T')[0];
        
        final validServerCount = (date == today || date == utcToday || date == istToday) ? serverCount : 0;
        final displayCount = max(activeUserMsgsToday, max(localCount, validServerCount));
        final limit = (data['aiDailyLimit'] as num?)?.toInt() ?? (tier == 'pro' ? 999 : tier == 'premium' ? 50 : 5);
        final isPro = tier == 'pro';
        
        final progress = (displayCount / limit).clamp(0.0, 1.0);

        return GestureDetector(
          onTap: isPro ? null : () => openPaywall(context),
          child: Container(
            margin: const EdgeInsets.only(right: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isPro) Icon(PhosphorIcons.lightning(PhosphorIconsStyle.fill), color: Colors.orange, size: 12),
                    const SizedBox(width: 4),
                    Text(isPro ? 'UNLIMITED AI' : '$displayCount/$limit FREE', 
                      style: TextStyle(color: isPro ? AppColors.primaryColor : Colors.orange, fontWeight: FontWeight.w900, fontSize: 10, letterSpacing: 0.5)),
                  ],
                ),
                if (!isPro) ...[
                  const SizedBox(height: 4),
                  SizedBox(
                    width: 60,
                    height: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: progress,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation(progress > 0.8 ? Colors.red : Colors.orange),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWelcomeState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.primaryColor.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(PhosphorIcons.robot(), color: AppColors.primaryColor, size: 48),
            ),
            const SizedBox(height: 24),
            const Text('Ask me about your spending, how to save more, or explain complex financial terms!',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.white, fontSize: 18, height: 1.5)),
            const SizedBox(height: 40),
            if (_dynamicSuggestions.isEmpty) ...[
              _buildSuggestionCard('How can I save more this month?'),
              _buildSuggestionCard('Analyze my top spending categories'),
            ] else
              ..._dynamicSuggestions.map((s) => _buildSuggestionCard(s)),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionCard(String text) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () {
            _messageController.text = text;
            _sendMessage();
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(PhosphorIcons.sparkle(), color: AppColors.primaryColor, size: 18),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: const TextStyle(color: AppColors.textMain, fontSize: 14))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(_ChatMessage msg) {
    final isUser = msg.role == 'user';
    final isWeb = MediaQuery.of(context).size.width > 900;
    final hasFeedback = msg.feedback != null;
    final timeStr = msg.timestamp != null ? DateFormat('hh:mm a').format(msg.timestamp!) : '';
    final dateStr = msg.timestamp != null ? DateFormat('MMM dd').format(msg.timestamp!) : '';

    // Show typing indicator for in-progress assistant messages
    if (!isUser && msg.text.isEmpty) {
      return _buildTypingIndicator();
    }

    Map<String, dynamic>? action;
    String displayMarkdown = msg.text;
    if (!isUser) {
      action = _extractFreshStartAction(msg.text);
      if (action != null) {
        displayMarkdown = _cleanMessageText(msg.text);
      }
    }

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(14),
            constraints: BoxConstraints(maxWidth: isWeb ? 700 : MediaQuery.of(context).size.width * 0.82),
            decoration: BoxDecoration(
              color: isUser ? AppColors.primaryColor : AppColors.surface,
              borderRadius: BorderRadius.circular(20).copyWith(
                bottomRight: isUser ? const Radius.circular(4) : const Radius.circular(20),
                bottomLeft: isUser ? const Radius.circular(20) : const Radius.circular(4),
              ),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                isUser
                    ? Text(msg.text, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarkdownBody(
                            data: displayMarkdown,
                            styleSheet: MarkdownStyleSheet(
                              p: const TextStyle(color: AppColors.textMain, fontSize: 15, height: 1.6),
                              strong: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold),
                              listBullet: const TextStyle(color: AppColors.primaryColor),
                              h3: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                          ),
                          if (action != null) _buildFreshStartActionCard(msg, action),
                        ],
                      ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isUser && msg.id != null) ...[
                      _FeedbackButton(
                        icon: PhosphorIcons.thumbsUp(),
                        color: hasFeedback && msg.feedback == true ? AppColors.primaryColor : AppColors.textMuted.withOpacity(0.5),
                        onTap: hasFeedback ? null : () => _sendFeedback(msg.id!, true),
                        tooltip: 'Helpful',
                      ),
                      _FeedbackButton(
                        icon: PhosphorIcons.thumbsDown(),
                        color: hasFeedback && msg.feedback == false ? Colors.red : AppColors.textMuted.withOpacity(0.5),
                        onTap: hasFeedback ? null : () => _sendFeedback(msg.id!, false),
                        tooltip: 'Not helpful',
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: Icon(
                          _playingMessageId == msg.id ? PhosphorIcons.speakerSlash() : PhosphorIcons.speakerHigh(),
                          size: 16,
                          color: _playingMessageId == msg.id ? AppColors.warning : AppColors.primaryColor.withOpacity(0.7),
                        ),
                        onPressed: () => _speak(msg.text, messageId: msg.id),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                      ),
                      const Spacer(),
                    ] else if (isUser)
                      const Spacer(),
                    Text('$dateStr • $timeStr',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: isUser ? Colors.white70 : AppColors.textMuted.withOpacity(0.6))),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primaryColor),
            ),
            const SizedBox(width: 12),
            const Text(
              'AI is thinking\u2026',
              style: TextStyle(color: AppColors.textMuted, fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickSuggestionsRow() {
    if (_dynamicSuggestions.isEmpty) return const SizedBox.shrink();
    final suggestions = _dynamicSuggestions.take(3).toList();

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        itemCount: suggestions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final text = suggestions[index];
          return Material(
            color: AppColors.surface.withOpacity(0.6),
            borderRadius: BorderRadius.circular(19),
            child: InkWell(
              onTap: () {
                _messageController.text = text;
                _messageController.selection = TextSelection.fromPosition(
                  TextPosition(offset: _messageController.text.length),
                );
              },
              borderRadius: BorderRadius.circular(19),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(color: AppColors.border.withOpacity(0.4)),
                ),
                child: Center(
                  child: Text(
                    text,
                    style: TextStyle(color: AppColors.textMuted.withOpacity(0.9), fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildInputArea(bool isWeb) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 6, 16, isWeb ? 4 : 6),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        border: Border(top: BorderSide(color: AppColors.border.withOpacity(0.3))),
      ),
      child: Row(
        children: [
          _CircleActionButton(
            icon: _isListening ? PhosphorIcons.microphoneStage(PhosphorIconsStyle.fill) : PhosphorIcons.microphone(),
            onTap: _listen,
            color: _isListening ? Colors.red : AppColors.surface,
            iconColor: _isListening ? Colors.white : AppColors.primaryColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border.withOpacity(0.3)),
              ),
              child: TextField(
                controller: _messageController,
                style: const TextStyle(color: AppColors.textMain, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'Ask your AI Coach...',
                  hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _CircleActionButton(
            icon: PhosphorIcons.paperPlaneRight(),
            onTap: _sendMessage,
            isEnabled: !_loading,
          ),
        ],
      ),
    );
  }

  // --- FRESH START ACTION HANDLERS ---

  Map<String, dynamic>? _extractFreshStartAction(String text) {
    if (text.isEmpty) return null;
    final reg = RegExp(r'```(?:action:fresh_start|json)\s*(\{[\s\S]*?\})\s*```');
    final match = reg.firstMatch(text);
    if (match != null) {
      try {
        final jsonStr = match.group(1);
        if (jsonStr != null) {
          final map = jsonDecode(jsonStr);
          if (map is Map<String, dynamic>) return map;
        }
      } catch (_) {}
    }
    // Also check for informal patterns if the model mentioned fresh start, reset, or delete
    final lower = text.toLowerCase();
    if (lower.contains('fresh start') || lower.contains('reset') || lower.contains('clear') || lower.contains('delete')) {
      final matchDays = RegExp(r'(?:past|last)\s+(\d+)\s+days').firstMatch(lower);
      if (matchDays != null) {
        final d = int.tryParse(matchDays.group(1) ?? '') ?? 14;
        return {'timeframe': 'custom', 'days': d, 'targetBalance': 0};
      } else if (lower.contains('zero') || lower.contains(' 0') || lower.contains('all') || lower.contains('everything')) {
        return {'timeframe': 'all_time', 'days': 0, 'targetBalance': 0};
      } else if (lower.contains('month')) {
        return {'timeframe': 'last_month', 'targetBalance': 0};
      } else if (lower.contains('action card') || lower.contains('confirm') || lower.contains('execute')) {
        return {'timeframe': 'all_time', 'days': 0, 'targetBalance': 0};
      }
    }
    return null;
  }

  String _cleanMessageText(String text) {
    final reg = RegExp(r'```(?:action:fresh_start|json)\s*\{[\s\S]*?\}\s*```');
    return text.replaceAll(reg, '').trim();
  }

  Widget _buildFreshStartActionCard(_ChatMessage msg, Map<String, dynamic> action) {
    final days = (action['days'] as num?)?.toInt();
    final timeframeStr = action['timeframe'] == 'last_month'
        ? 'Last Month'
        : (action['timeframe'] == 'all_time'
            ? 'All Transactions (Reset Balance to 0)'
            : (days != null && days > 0
                ? 'Past $days Days'
                : (action['timeframe'] == 'past_14_days' ? 'Past 14 Days' : 'Selected Timeframe')));
    final targetBal = action['targetBalance'] != null ? (action['targetBalance'] as num).toDouble() : null;

    final user = ref.watch(currentUserProvider);
    final perms = ref.watch(workspacePermissionsProvider);
    final wsAsync = ref.watch(workspaceProvider);
    final canReset = RbacHelper.canResetWorkspace(perms, wsAsync.activeWorkspace, user?.uid);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.primaryColor.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(PhosphorIcons.sparkle(), color: AppColors.primaryColor, size: 16),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Action Proposal: Fresh Start',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textMain,
                  ),
                ),
              ),
              if (msg.executedAction)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.green.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, color: Colors.green, size: 14),
                      SizedBox(width: 4),
                      Text('Completed', style: TextStyle(color: Colors.green, fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '• Timeframe: $timeframeStr\n' +
                (targetBal != null ? '• Reset Total Balance to: ${Formatters.number(targetBal)}\n' : '') +
                '• Protection: Loans & Savings Goals will NOT be deleted.',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4),
          ),
          const SizedBox(height: 10),
          if (!msg.executedAction)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _downloadBackupForAction(action),
                    icon: Icon(PhosphorIcons.downloadSimple(), size: 14),
                    label: const Text('Backup CSV', style: TextStyle(fontSize: 11)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primaryColor,
                      side: BorderSide(color: AppColors.primaryColor.withOpacity(0.4)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: canReset ? () => _executeActionProposal(msg, action) : null,
                    icon: Icon(canReset ? PhosphorIcons.lightning() : PhosphorIcons.lock(), size: 14),
                    label: Text(canReset ? 'Confirm & Execute' : 'Admin Only', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryColor,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.surface,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _executeActionProposal(_ChatMessage msg, Map<String, dynamic> action) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final timeframe = action['timeframe'] as String?;
    final days = (action['days'] as num?)?.toInt();
    final targetBalance = (action['targetBalance'] as num?)?.toDouble();

    DateTime? start;
    DateTime? end;
    final now = DateTime.now();

    if (timeframe == 'last_month') {
      final firstOfThisMonth = DateTime(now.year, now.month, 1);
      end = firstOfThisMonth.subtract(const Duration(milliseconds: 1));
      start = DateTime(end.year, end.month, 1);
    } else if (days != null && days > 0) {
      start = now.subtract(Duration(days: days));
      end = now;
    } else if (timeframe == 'past_14_days') {
      start = now.subtract(const Duration(days: 14));
      end = now;
    } else if (timeframe == 'past_30_days') {
      start = now.subtract(const Duration(days: 30));
      end = now;
    }

    try {
      final txs = await ref.read(firestoreServiceProvider).getEligibleFreshStartTransactions(
            workspaceId,
            startDate: start,
            endDate: end,
          );

      await ref.read(firestoreServiceProvider).executeFreshStart(
            workspaceId: workspaceId,
            userId: user.uid,
            userName: user.displayName ?? user.email?.split('@').first ?? 'User',
            transactionsToDelete: txs,
            targetBalance: targetBalance,
            deleteReceiptImages: true,
          );

      if (mounted) {
        setState(() {
          msg.executedAction = true;
          _messages.insert(
            0,
            _ChatMessage(
              role: 'assistant',
              text: '✅ **Fresh start complete!**\n\nI have safely removed ${txs.length} transactions from the requested timeframe' +
                  (targetBalance != null ? ' and set your balance to **${Formatters.number(targetBalance)}**.' : '.') +
                  '\n\nYour loans, debts, and savings goals remain completely intact.',
              timestamp: DateTime.now(),
            ),
          );
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _downloadBackupForAction(Map<String, dynamic> action) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;

    final timeframe = action['timeframe'] as String?;
    final days = (action['days'] as num?)?.toInt();

    DateTime? start;
    DateTime? end;
    final now = DateTime.now();

    if (timeframe == 'last_month') {
      final firstOfThisMonth = DateTime(now.year, now.month, 1);
      end = firstOfThisMonth.subtract(const Duration(milliseconds: 1));
      start = DateTime(end.year, end.month, 1);
    } else if (days != null && days > 0) {
      start = now.subtract(Duration(days: days));
      end = now;
    } else if (timeframe == 'past_14_days') {
      start = now.subtract(const Duration(days: 14));
      end = now;
    } else if (timeframe == 'past_30_days') {
      start = now.subtract(const Duration(days: 30));
      end = now;
    }

    try {
      final txs = await ref.read(firestoreServiceProvider).getEligibleFreshStartTransactions(
            workspaceId,
            startDate: start,
            endDate: end,
          );
      if (txs.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No transactions found in this timeframe.')),
          );
        }
        return;
      }
      await ref.read(exportServiceProvider).exportToCsv(txs);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup exported (${txs.length} transactions)'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e'), backgroundColor: AppColors.danger),
        );
      }
    }
  }
}

class _CircleActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isEnabled;
  final Color? color;
  final Color? iconColor;
  const _CircleActionButton({
    required this.icon, 
    required this.onTap, 
    this.isEnabled = true,
    this.color,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? (isEnabled ? AppColors.primaryColor : AppColors.surface),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: isEnabled ? onTap : null,
        customBorder: const CircleBorder(),
        child: Container(
          padding: const EdgeInsets.all(12),
          child: Icon(icon, color: iconColor ?? Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _FeedbackButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final String tooltip;

  const _FeedbackButton({
    required this.icon,
    required this.color,
    this.onTap,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
  }
}

class _ChatMessage {
  final String role;
  final String text;
  final String? id;
  final bool? feedback;
  final DateTime? timestamp;
  bool executedAction;

  _ChatMessage({
    required this.role,
    required this.text,
    this.id,
    this.feedback,
    this.timestamp,
    this.executedAction = false,
  });
}
