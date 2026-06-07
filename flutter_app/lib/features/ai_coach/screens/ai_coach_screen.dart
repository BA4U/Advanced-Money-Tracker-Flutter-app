import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/gemini_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../workspace/providers/workspace_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';

class AICoachScreen extends ConsumerStatefulWidget {
  const AICoachScreen({super.key});

  @override
  ConsumerState<AICoachScreen> createState() => _AICoachScreenState();
}

class _AICoachScreenState extends ConsumerState<AICoachScreen> {
  final _messageController = TextEditingController();
  final _messages = <_ChatMessage>[];
  final _scrollController = ScrollController();
  bool _loading = false;
  List<String> _dynamicSuggestions = [];
  bool _isTtsEnabled = false;
  
  // Voice & TTS
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _isListening = false;
  String _lastWords = '';

  @override
  void initState() {
    super.initState();
    _initTts();
    _loadChatHistory();
    _loadUserPreferences();
    _generateDynamicSuggestions();
  }

  Future<void> _loadChatHistory() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() => _loading = true);

    try {
      final firestore = ref.read(firestoreServiceProvider);
      final thirtyDaysAgo = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;

      final snapshot = await firestore.db
          .collection('users')
          .doc(user.uid)
          .collection('chats')
          .where('timestamp', isGreaterThanOrEqualTo: thirtyDaysAgo)
          .orderBy('timestamp', descending: false)
          .get();

      if (mounted) {
        setState(() {
          _messages.clear();
          for (var doc in snapshot.docs) {
            final data = doc.data();
            _messages.add(_ChatMessage(
              role: data['role'] ?? 'user',
              text: data['text'] ?? '',
            ));
          }
          _loading = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Error loading chat history: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveMessage(String role, String text) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    try {
      final firestore = ref.read(firestoreServiceProvider);
      await firestore.db
          .collection('users')
          .doc(user.uid)
          .collection('chats')
          .add({
        'role': role,
        'text': text,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      debugPrint('Error saving message: $e');
    }
  }

  Future<void> _loadUserPreferences() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    
    final doc = await ref.read(firestoreServiceProvider).userDoc(user.uid).get();
    if (mounted) {
      setState(() {
        _isTtsEnabled = doc.data()?['ttsEnabled'] as bool? ?? false;
      });
    }
  }

  Future<void> _generateDynamicSuggestions() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
    final firestore = ref.read(firestoreServiceProvider);

    final txs = await firestore.transactions.where('userId', isEqualTo: workspaceId).limit(10).get();
    final goals = await firestore.userGoals(workspaceId).limit(5).get();
    
    if (!mounted) return;

    setState(() {
      _dynamicSuggestions = [
        'How can I save more this month?',
        'Analyze my top spending categories',
      ];

      if (goals.docs.isNotEmpty) {
        final goalData = goals.docs.first.data() as Map<String, dynamic>;
        final goalName = goalData['name'];
        _dynamicSuggestions.add('How can I reach my "$goalName" goal faster?');
      }

      if (txs.docs.isNotEmpty) {
        _dynamicSuggestions.add('Show me a summary of my last 5 transactions');
      } else {
        _dynamicSuggestions.add('How do I start tracking my expenses?');
      }
    });
  }

  void _initTts() async {
    await _tts.setLanguage("en-US");
    await _tts.setPitch(1.0);
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _tts.stop();
    super.dispose();
  }

  Future<void> _speak(String text) async {
    String cleanText = text.replaceAll(RegExp(r'[#*_]'), '');
    await _tts.speak(cleanText);
  }

  void _listen() async {
    if (!_isListening) {
      bool available = await _speech.initialize(
        onStatus: (val) => print('onStatus: $val'),
        onError: (val) => print('onError: $val'),
      );
      if (available) {
        setState(() => _isListening = true);
        
        final user = ref.read(currentUserProvider);
        String localeId = 'en-US';
        if (user != null) {
          final doc = await ref.read(firestoreServiceProvider).userDoc(user.uid).get();
          final lang = doc.data()?['language'] ?? 'en';
          localeId = lang == 'hi' ? 'hi-IN' : 'en-US';
        }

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

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() {
      _messages.add(_ChatMessage(role: 'user', text: text));
      _loading = true;
    });
    _messageController.clear();
    _scrollToBottom();

    await _saveMessage('user', text);

    try {
      String contextData = '';
      final firestore = ref.read(firestoreServiceProvider);
      final workspaceId = ref.read(activeWorkspaceProvider) ?? user.uid;
      final txs = await firestore.transactions.where('userId', isEqualTo: workspaceId).limit(20).get();
      contextData = 'Recent Transactions: \${txs.docs.map((d) => d.data()).toList()}';

      final response = await ref.read(geminiServiceProvider).getFinancialAdvice(user.uid, text, contextData);
      
      await _saveMessage('assistant', response);

      final userDoc = await firestore.userDoc(user.uid).get();
      final userData = userDoc.data() as Map<String, dynamic>? ?? {};
      final lang = userData['language'] ?? 'en';
      await _tts.setLanguage(lang == 'hi' ? 'hi-IN' : 'en-US');

      if (mounted) {
        setState(() {
          _messages.add(_ChatMessage(role: 'assistant', text: response));
          _loading = false;
        });
        if (_isTtsEnabled) {
          _speak(response);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add(_ChatMessage(role: 'assistant', text: 'Sorry, I encountered an error. Please try again.'));
          _loading = false;
        });
      }
    }

    _scrollToBottom();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isWeb = MediaQuery.of(context).size.width > 900;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const Text('AI Coach', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          _buildUsageIndicator(),
        ],
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            children: [
              Expanded(
                child: _messages.isEmpty && !_loading
                    ? _buildWelcomeState()
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(20),
                        itemCount: _messages.length + (_loading ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == _messages.length) {
                            return _buildTypingIndicator();
                          }
                          return _buildMessageBubble(_messages[index]);
                        },
                      ),
              ),
              _buildInputArea(isWeb),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUsageIndicator() {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const SizedBox.shrink();

    return StreamBuilder<DocumentSnapshot>(
      stream: ref.read(firestoreServiceProvider).userDoc(user.uid).snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        
        final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
        final tier = data['tier'] ?? 'free';
        final count = data['aiUsageCount'] ?? 0;
        final date = data['lastAiUsageDate'] ?? '';
        final today = DateTime.now().toIso8601String().split('T')[0];
        
        final displayCount = (date == today) ? count : 0;
        final limit = data['aiDailyLimit'] ?? (tier == 'pro' ? 50 : tier == 'premium' ? 20 : 5);
        final isPro = tier == 'pro';
        
        final progress = (displayCount / limit).clamp(0.0, 1.0);

        return GestureDetector(
          onTap: isPro ? null : () => context.push('/premium'),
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
                    Text(isPro ? 'UNLIMITED AI' : '\$displayCount/\$limit FREE',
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
            const Text('Smart Financial Coach',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textMain)),
            const SizedBox(height: 12),
            const Text('Ask me about your spending, how to save more, or explain complex financial terms!',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 15, height: 1.5)),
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

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        constraints: BoxConstraints(maxWidth: isWeb ? 700 : MediaQuery.of(context).size.width * 0.85),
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
        child: isUser
            ? Text(msg.text, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MarkdownBody(
                    data: msg.text,
                    styleSheet: MarkdownStyleSheet(
                      p: const TextStyle(color: AppColors.textMain, fontSize: 15, height: 1.6),
                      strong: const TextStyle(color: AppColors.primaryColor, fontWeight: FontWeight.bold),
                      listBullet: const TextStyle(color: AppColors.primaryColor),
                      h3: const TextStyle(color: AppColors.textMain, fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      IconButton(
                        icon: Icon(PhosphorIcons.speakerHigh(), size: 18, color: AppColors.primaryColor),
                        onPressed: () => _speak(msg.text),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        tooltip: 'Listen to response',
                      ),
                    ],
                  ),
                ],
              ),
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
        child: const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    );
  }

  Widget _buildInputArea(bool isWeb) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 8, 16, isWeb ? 24 : 32),
      decoration: BoxDecoration(
        color: AppColors.bgDeep,
        border: Border(top: BorderSide(color: AppColors.border.withOpacity(0.5))),
      ),
      child: Row(
        children: [
          _CircleActionButton(
            icon: _isListening ? PhosphorIcons.microphoneStage(PhosphorIconsStyle.fill) : PhosphorIcons.microphone(),
            onTap: _listen,
            color: _isListening ? Colors.red : AppColors.surface,
            iconColor: _isListening ? Colors.white : AppColors.primaryColor,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border.withOpacity(0.5)),
              ),
              child: TextField(
                controller: _messageController,
                style: const TextStyle(color: AppColors.textMain),
                decoration: const InputDecoration(
                  hintText: 'Type your message...',
                  hintStyle: TextStyle(color: AppColors.textMuted),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
          ),
          const SizedBox(width: 12),
          _CircleActionButton(
            icon: PhosphorIcons.paperPlaneRight(),
            onTap: _sendMessage,
            isEnabled: !_loading,
          ),
        ],
      ),
    );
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

class _ChatMessage {
  final String role;
  final String text;
  _ChatMessage({required this.role, required this.text});
}
