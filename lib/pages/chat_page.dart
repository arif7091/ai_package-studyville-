import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_riverpod/jaspr_riverpod.dart';
import 'package:dio/dio.dart';
import '../constants/api_urls.dart';
import '../services/api_service.dart';
import '../utils/server_storage.dart' if (dart.library.html) '../utils/web_storage.dart';

class ChatMessage {
  final String role;
  final String content;

  ChatMessage({required this.role, required this.content});
}

class ChatSession {
  final String id;
  final String title;
  final String? fileKey;
  final List<ChatMessage> messages;

  ChatSession({required this.id, required this.title, this.fileKey, required this.messages});

  ChatSession copyWith({String? title, String? fileKey, List<ChatMessage>? messages}) {
    return ChatSession(
      id: id,
      title: title ?? this.title,
      fileKey: fileKey ?? this.fileKey,
      messages: messages ?? this.messages,
    );
  }
}

class ChatState {
  final bool isInitialized;
  final bool sidebarOpen;
  final bool isLoading;
  final bool isPdfKeyLoading;
  final bool isAiActive;
  final String activeSessionId;
  final List<ChatSession> sessions;
  final String inputText;
  final int inputResetCounter;
  final String openAiKey;
  final String pdfKey;
  final String deviceId;

  const ChatState({
    this.isInitialized = false,
    this.sidebarOpen = true,
    this.isLoading = false,
    this.isPdfKeyLoading = true,
    this.isAiActive = true,
    this.activeSessionId = 'session-1',
    this.sessions = const [],
    this.inputText = '',
    this.inputResetCounter = 0,
    this.openAiKey = '',
    this.pdfKey = '',
    this.deviceId = '',
  });

  ChatState copyWith({
    bool? isInitialized,
    bool? sidebarOpen,
    bool? isLoading,
    bool? isPdfKeyLoading,
    bool? isAiActive,
    String? activeSessionId,
    List<ChatSession>? sessions,
    String? inputText,
    int? inputResetCounter,
    String? openAiKey,
    String? pdfKey,
    String? deviceId,
  }) {
    return ChatState(
      isInitialized: isInitialized ?? this.isInitialized,
      sidebarOpen: sidebarOpen ?? this.sidebarOpen,
      isLoading: isLoading ?? this.isLoading,
      isPdfKeyLoading: isPdfKeyLoading ?? this.isPdfKeyLoading,
      isAiActive: isAiActive ?? this.isAiActive,
      activeSessionId: activeSessionId ?? this.activeSessionId,
      sessions: sessions ?? this.sessions,
      inputText: inputText ?? this.inputText,
      inputResetCounter: inputResetCounter ?? this.inputResetCounter,
      openAiKey: openAiKey ?? this.openAiKey,
      pdfKey: pdfKey ?? this.pdfKey,
      deviceId: deviceId ?? this.deviceId,
    );
  }
}

class ChatNotifier extends Notifier<ChatState> {
  final ApiService _apiService = ApiService();

  @override
  ChatState build() {
    return ChatState(
      sessions: [
        ChatSession(
          id: 'session-1',
          title: 'New Chat',
          messages: [
            ChatMessage(role: 'assistant', content: 'Hello 👋 Ask any question from this chapter!'),
          ],
        ),
      ],
    );
  }

  Future<void> initData(String bookId, String chapterId, {bool forceReload = false}) async {
    if (state.isInitialized && !forceReload) return;

    print("InitData called - Book: $bookId, Chapter: $chapterId");

    state = state.copyWith(isInitialized: true, isPdfKeyLoading: true);

    String devId = getLocalStorage('chatpdf_device_id');
    if (devId.isEmpty) {
      devId = 'device_${DateTime.now().millisecondsSinceEpoch}';
      setLocalStorage('chatpdf_device_id', devId);
    }

    state = state.copyWith(deviceId: devId);
    final token = AppInfo.defaultToken;
    final dio = Dio();

    final results = await Future.wait([
      _apiService.getChapters(bookId),
      _apiService.getAiKey(bookId),
      _apiService.getPdfKey(chapterId),
      _fetchHistorySessions(dio, token, devId),
    ]);

    final aiConfig = results[1] as AiKeyConfig;
    final fetchedPdfKey = (results[2] as String?) ?? '';
    final fetchedSessions = results[3] as List<ChatSession>;

    print("Fetched AI Active: ${aiConfig.isActive} | PDF Key: $fetchedPdfKey");

    state = state.copyWith(
      isPdfKeyLoading: false,
      isAiActive: aiConfig.hasValidKey,
      openAiKey: aiConfig.apiKey,
      pdfKey: fetchedPdfKey,
      sessions: fetchedSessions.isNotEmpty ? fetchedSessions : state.sessions,
      activeSessionId: fetchedSessions.isNotEmpty ? fetchedSessions.first.id : state.activeSessionId,
    );
  }

  Future<List<ChatSession>> _fetchHistorySessions(Dio dio, String token, String devId) async {
    final List<ChatSession> fetchedSessions = [];
    try {
      final historyRes = await dio.post(
        ApiUrls.aiChatHistoryList,
        data: {
          "CBT_REQUEST_DATA": {"PR_TOKEN": token, "PR_DEVICE_ID": devId},
        },
      );

      if (historyRes.data?['STATUS'] == 'SUCCESS' && historyRes.data['DATA'] is List) {
        final List historyData = historyRes.data['DATA'];
        final Map<String, List<dynamic>> grouped = {};

        for (var item in historyData) {
          String fileKey = item['PR_FILE_KEY'] ?? 'unknown';
          if (fileKey.isEmpty) fileKey = 'unknown';
          grouped.putIfAbsent(fileKey, () => []).add(item);
        }

        grouped.forEach((fileKey, records) {
          final List<ChatMessage> msgs = [];
          for (var record in records.reversed) {
            if (record['PR_ASK_QUESTION'] != null && record['PR_ASK_QUESTION'].toString().isNotEmpty) {
              msgs.add(ChatMessage(role: 'user', content: record['PR_ASK_QUESTION']));
            }
            if (record['PR_ANSWER'] != null && record['PR_ANSWER'].toString().isNotEmpty) {
              msgs.add(ChatMessage(role: 'assistant', content: record['PR_ANSWER']));
            }
          }
          if (msgs.isNotEmpty) {
            fetchedSessions.add(
              ChatSession(
                id: 'session-$fileKey',
                title: msgs.first.content.length > 30
                    ? '${msgs.first.content.substring(0, 30)}...'
                    : msgs.first.content,
                fileKey: fileKey,
                messages: msgs,
              ),
            );
          }
        });
      }
    } catch (e) {
      print("History API Error: $e");
    }
    return fetchedSessions;
  }

  void toggleSidebar() => state = state.copyWith(sidebarOpen: !state.sidebarOpen);

  void updateInput(String text) => state = state.copyWith(inputText: text);

  void createNewChat() {
    final newId = 'session-${DateTime.now().millisecondsSinceEpoch}';
    final newSession = ChatSession(
      id: newId,
      title: 'New Chat',
      messages: [
        ChatMessage(role: 'assistant', content: 'Hello 👋 Ask any question from this chapter!'),
      ],
    );
    state = state.copyWith(
      sessions: [newSession, ...state.sessions],
      activeSessionId: newId,
    );
  }

  void selectSession(String id) => state = state.copyWith(activeSessionId: id);

  Future<void> sendMessage() async {
    if (state.inputText.trim().isEmpty || state.isLoading) return;

    final question = state.inputText.trim();
    state = state.copyWith(
      inputText: '',
      inputResetCounter: state.inputResetCounter + 1,
      isLoading: true,
    );

    _addMessageToActiveSession(ChatMessage(role: 'user', content: question));

    if (!state.isAiActive || state.openAiKey.isEmpty) {
      _addMessageToActiveSession(
        ChatMessage(role: 'assistant', content: '⚠️ AI assistant is not enabled for this book.'),
      );
      state = state.copyWith(isLoading: false);
      return;
    }

    try {
      final dio = Dio();
      final activeSession = state.sessions.firstWhere(
            (s) => s.id == state.activeSessionId,
        orElse: () => state.sessions.first,
      );

      final aiResponse = await dio.post(
        ApiUrls.openAiResponses,
        options: Options(
          headers: {
            "Content-Type": "application/json",
            "Authorization": "Bearer ${state.openAiKey}",
          },
          validateStatus: (status) => true,
        ),
        data: {
          "model": "gpt-4.1-mini",
          "input": [
            {
              "role": "user",
              "content": [
                if (state.pdfKey.isNotEmpty) {"type": "input_file", "file_id": state.pdfKey},
                {"type": "input_text", "text": question},
              ],
            },
          ],
        },
      );

      String answerText = "No response from AI.";

      if (aiResponse.statusCode == 200) {
        final outputData = aiResponse.data['output'] as List?;
        if (outputData != null && outputData.isNotEmpty) {
          final contentList = outputData[0]['content'] as List?;
          if (contentList != null) {
            final textItem = contentList.firstWhere(
                  (item) => item['type'] == 'output_text',
              orElse: () => null,
            );
            if (textItem != null) answerText = textItem['text'];
          }
        }
      } else if (aiResponse.statusCode == 401) {
        answerText = "⚠️ Error 401: Invalid or expired AI Key.";
      } else {
        answerText = "⚠️ API Error: Code ${aiResponse.statusCode}. Check payload format.";
      }

      try {
        final token = AppInfo.defaultToken;
        await dio.post(
          ApiUrls.aiChatHistory,
          data: {
            "CBT_REQUEST_DATA": {
              "PR_TOKEN": token,
              "PR_HISTORY_ID": null,
              "PR_QUESTION": question,
              "PR_ANSWER": answerText,
              "PR_DEVICE_ID": state.deviceId,
              "PR_SESSION_ID": activeSession.id,
            },
          },
        );
      } catch (e) {
        print("History Save Error: $e");
      }

      _addMessageToActiveSession(ChatMessage(role: 'assistant', content: answerText));
    } catch (e) {
      print("AI Chat Error: $e");
      _addMessageToActiveSession(ChatMessage(role: 'assistant', content: '⚠️ Sorry, request failed.'));
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  void _addMessageToActiveSession(ChatMessage msg) {
    final updatedSessions = state.sessions.map((s) {
      if (s.id == state.activeSessionId) {
        return s.copyWith(
          messages: [...s.messages, msg],
          title: (s.title == 'New Chat' && msg.role == 'user')
              ? (msg.content.length > 30 ? '${msg.content.substring(0, 30)}...' : msg.content)
              : s.title,
        );
      }
      return s;
    }).toList();
    state = state.copyWith(sessions: updatedSessions);
  }
}

final chatPageProvider = NotifierProvider.autoDispose<ChatNotifier, ChatState>(
  ChatNotifier.new,
);

@client
class ChatPage extends StatefulComponent {
  final String? bookId;
  final String? chapterId;

  const ChatPage({super.key, this.bookId, this.chapterId});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      context.read(chatPageProvider.notifier).initData(component.bookId ?? '', component.chapterId ?? '');
    });
  }

  @override
  void didUpdateComponent(covariant ChatPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.bookId != component.bookId || oldComponent.chapterId != component.chapterId) {
      Future.microtask(() {
        context.read(chatPageProvider.notifier).initData(
          component.bookId ?? '',
          component.chapterId ?? '',
          forceReload: true,
        );
      });
    }
  }

  @override
  Component build(BuildContext context) {
    final state = context.watch(chatPageProvider);
    final notifier = context.read(chatPageProvider.notifier);
    final activeSession = state.sessions.firstWhere(
          (s) => s.id == state.activeSessionId,
      orElse: () => state.sessions.first,
    );

    return div(classes: 'flex h-screen max-h-screen w-full bg-slate-50 font-sans overflow-hidden relative', [
      if (state.sidebarOpen)
        div(
          classes: 'fixed inset-0 bg-slate-900/50 backdrop-blur-xs z-30 md:hidden',
          events: {'click': (e) => notifier.toggleSidebar()},
          [],
        ),

      div(
        classes:
        '${state.sidebarOpen ? "fixed inset-y-0 left-0 w-[275px] md:static md:w-[280px] shadow-2xl md:shadow-none" : " hidden md:flex md:w-20"} flex-shrink-0 transition-all duration-300 ease-in-out bg-[#00386A] border-r border-[#0B336C] flex flex-col z-40 md:z-20 overflow-hidden',
        [
          div(classes: 'flex items-center justify-between px-4 py-3.5 md:p-4 border-b border-[#0B336C] min-h-[60px] md:min-h-[72px] shrink-0', [
            if (state.sidebarOpen)
              div(classes: 'flex items-center gap-3 overflow-hidden', [
                div(
                  classes:
                  'w-8 h-8 rounded-lg bg-gradient-to-br from-[#E6A827] to-[#D69A1E] flex items-center justify-center shadow-lg shrink-0',
                  [
                    span(classes: 'text-[#00386A] text-sm font-black', [text('✨')]),
                  ],
                ),
                div(classes: 'truncate', [
                  h2(classes: 'text-sm font-black text-white tracking-wide truncate', [text('AI Assistant')]),
                  p(classes: 'text-[10px] font-bold text-[#F8D283] uppercase tracking-widest', [text('PDF Chat')]),
                ]),
              ]),

            button(
              type: ButtonType.button,
              classes:
              'w-9 h-9 md:w-10 md:h-10 rounded-xl bg-[#00284D] hover:bg-[#0B336C] transition-colors flex items-center justify-center text-[#F8D998] cursor-pointer shrink-0 ${!state.sidebarOpen ? "mx-auto" : ""}',
              events: {'click': (e) => notifier.toggleSidebar()},
              [
                span(classes: 'text-base md:text-lg', [text(state.sidebarOpen ? "◀" : "☰")]),
              ],
            ),
          ]),

          div(classes: 'flex-1 overflow-hidden flex flex-col p-3 gap-3.5 md:gap-4', [
            button(
              type: ButtonType.button,
              events: {'click': (e) => notifier.createNewChat()},
              classes:
              'w-full flex items-center justify-center gap-2.5 md:gap-3 py-3 md:py-3.5 rounded-xl bg-gradient-to-r from-[#D69A1E] to-[#E6A827] hover:from-[#E6A827] hover:to-[#F3C972] text-[#00386A] shadow-lg shadow-black/20 hover:-translate-y-0.5 transition-all duration-300 flex-shrink-0 cursor-pointer',
              [
                span(classes: 'text-base md:text-lg', [text('➕')]),
                if (state.sidebarOpen) span(classes: 'text-sm font-black tracking-wide', [text('New Chat')]),
              ],
            ),

            div(classes: 'flex-1 overflow-y-auto space-y-1.5 custom-scrollbar pr-1', [
              if (state.sidebarOpen)
                p(classes: 'text-[10px] font-black text-[#F8D283]/70 uppercase tracking-widest pl-2 mb-2.5 mt-1', [
                  text('Recent Chats'),
                ]),

              for (var session in state.sessions)
                button(
                  type: ButtonType.button,
                  events: {'click': (e) => notifier.selectSession(session.id)},
                  classes:
                  'w-full flex items-center ${state.sidebarOpen ? "gap-3 px-3.5 md:px-4" : "justify-center px-0"} py-2.5 md:py-3 rounded-xl cursor-pointer transition-all duration-200 border border-transparent ${session.id == state.activeSessionId ? "bg-[#00284D] border-[#D69A1E]/50 shadow-sm" : "hover:bg-[#0B336C]/70"}',
                  [
                    span(
                      classes:
                      'text-sm opacity-90 shrink-0 ${session.id == state.activeSessionId ? "text-[#E6A827]" : "text-slate-300"}',
                      [text('💬')],
                    ),
                    if (state.sidebarOpen)
                      span(
                        classes:
                        'text-xs sm:text-sm font-bold truncate flex-1 text-left ${session.id == state.activeSessionId ? "text-[#F8D998]" : "text-slate-200"}',
                        [text(session.title)],
                      ),
                  ],
                ),
            ]),
          ]),
        ],
      ),

      div(classes: 'flex-1 flex flex-col h-full min-w-0 bg-slate-50 overflow-hidden', [
        div(
          classes:
          'shrink-0 w-full z-10 bg-white/95 backdrop-blur-md border-b border-slate-200 shadow-xs px-3 sm:px-4 md:px-6 py-2.5 md:py-4 flex items-center justify-between gap-2',
          [
            div(classes: 'flex items-center gap-2.5 md:gap-4 min-w-0 flex-1', [
              button(
                type: ButtonType.button,
                events: {'click': (e) => notifier.toggleSidebar()},
                classes:
                'md:hidden w-9 h-9 rounded-xl bg-slate-100 hover:bg-[#FFF8EB] text-[#00386A] flex items-center justify-center shrink-0 font-black text-lg active:scale-95 transition-transform cursor-pointer',
                [text('☰')],
              ),
              div(
                classes:
                'w-9 h-9 md:w-10 md:h-10 rounded-full bg-gradient-to-br from-[#FFF8EB] to-[#F8D998]/50 border border-[#F3C972] flex items-center justify-center text-lg md:text-xl shrink-0 shadow-inner',
                [text('🤖')],
              ),
              div(classes: 'truncate min-w-0 flex-1', [
                h2(classes: 'text-sm sm:text-base font-black text-[#00386A] truncate tracking-tight', [
                  text(activeSession.title),
                ]),
                div(classes: 'flex items-center gap-1.5 md:gap-2 mt-0.5', [
                  div(
                    classes:
                    'w-1.5 h-1.5 rounded-full shrink-0 ${state.isPdfKeyLoading ? "bg-amber-400 animate-pulse" : (state.isAiActive ? "bg-emerald-500" : "bg-rose-500")}',
                    [],
                  ),
                  p(classes: 'text-[11px] md:text-xs font-bold text-slate-500 truncate', [
                    text(
                      state.isPdfKeyLoading
                          ? 'Analyzing PDF...'
                          : (state.isAiActive ? 'Ready to help' : 'AI inactive for this book'),
                    ),
                  ]),
                ]),
              ]),
            ]),
            a(
              href: '/ai?bookid=${component.bookId ?? ""}',
              classes:
              'shrink-0 flex items-center justify-center px-3 py-1.5 sm:px-4 sm:py-2 md:px-5 md:py-2.5 rounded-xl bg-[#FFF8EB] border border-[#F3C972] text-xs md:text-sm font-black text-[#A37412] shadow-xs hover:bg-[#F8D998]/50 hover:text-[#00386A] transition-colors',
              [text('Exit Chat')],
            ),
          ],
        ),

        div(classes: 'flex-1 min-h-0 overflow-y-auto px-3 sm:px-4 md:px-8 py-4 md:py-6 scroll-smooth', [
          div(classes: 'max-w-4xl mx-auto flex flex-col gap-4 md:gap-6', [
            for (var msg in activeSession.messages)
              div(classes: 'flex items-end gap-2 sm:gap-3 md:gap-4 w-full ${msg.role == "user" ? "flex-row-reverse" : "flex-row"}', [
                if (msg.role != "user")
                  div(
                    classes:
                    'w-7 h-7 sm:w-8 sm:h-8 md:w-10 md:h-10 rounded-full bg-gradient-to-br from-[#00386A] to-[#0B336C] border border-[#E6A827]/40 flex items-center justify-center text-white text-xs md:text-sm shadow-md shrink-0 mb-0.5',
                    [text('🤖')],
                  )
                else
                  div(
                    classes:
                    'w-7 h-7 sm:w-8 sm:h-8 md:w-10 md:h-10 rounded-full bg-[#FFF8EB] border-2 border-[#F3C972] flex items-center justify-center text-[#00386A] text-xs md:text-sm shadow-xs shrink-0 mb-0.5',
                    [text('🧑‍🎓')],
                  ),

                div(
                  classes:
                  'relative max-w-[82%] sm:max-w-[80%] md:max-w-[75%] px-3.5 sm:px-5 md:px-6 py-2.5 sm:py-3.5 md:py-4 text-sm md:text-[15px] leading-relaxed shadow-xs break-words ${msg.role == "user" ? "bg-[#00386A] text-white rounded-2xl md:rounded-[1.5rem] rounded-br-xs" : "bg-white text-slate-800 rounded-2xl md:rounded-[1.5rem] rounded-bl-xs border border-slate-100"}',
                  [
                    p(classes: 'whitespace-pre-wrap font-medium m-0', [text(msg.content)]),
                  ],
                ),
              ]),

            if (state.isLoading)
              div(classes: 'flex items-end gap-2.5 md:gap-4 w-full', [
                div(
                  classes:
                  'w-7 h-7 sm:w-8 sm:h-8 md:w-10 md:h-10 rounded-full bg-gradient-to-br from-[#00386A] to-[#0B336C] border border-[#E6A827]/40 flex items-center justify-center text-white text-xs md:text-sm shadow-md shrink-0 mb-0.5',
                  [text('🤖')],
                ),
                div(
                  classes:
                  'px-4 py-3 md:px-5 md:py-4 bg-white border border-slate-100 rounded-2xl md:rounded-[1.5rem] rounded-bl-xs shadow-xs flex items-center gap-1.5',
                  [
                    div(classes: 'w-2 h-2 rounded-full bg-[#D69A1E] animate-bounce', []),
                    div(
                      classes: 'w-2 h-2 rounded-full bg-[#D69A1E] animate-bounce',
                      attributes: {'style': 'animation-delay: 0.2s'},
                      [],
                    ),
                    div(
                      classes: 'w-2 h-2 rounded-full bg-[#D69A1E] animate-bounce',
                      attributes: {'style': 'animation-delay: 0.4s'},
                      [],
                    ),
                  ],
                ),
              ]),
          ]),
        ]),

        div(
          classes:
          'shrink-0 w-full bg-slate-50 border-t border-slate-200/60 md:border-none pt-2 pb-3 px-3 sm:px-4 md:pt-4 md:pb-6 md:px-8',
          [
            div(classes: 'max-w-4xl mx-auto', [
              div(
                classes:
                'relative flex items-end gap-1.5 md:gap-2 p-1.5 md:p-2 bg-white rounded-2xl md:rounded-[2rem] border border-slate-200 shadow-[0_8px_30px_rgba(0,0,0,0.06)] focus-within:border-[#D69A1E] focus-within:ring-3 md:focus-within:ring-4 focus-within:ring-[#FFF8EB] transition-all',
                [
                  textarea(
                    key: Key('chat_textarea_${state.inputResetCounter}'),
                    attributes: {
                      'placeholder': state.isPdfKeyLoading
                          ? 'Extracting knowledge from PDF...'
                          : 'Ask me anything about this chapter...',
                      'rows': '1',
                      if (state.inputResetCounter > 0) 'autofocus': '',
                    },
                    classes:
                    'flex-1 max-h-28 md:max-h-32 min-w-0 bg-transparent px-3 py-2 md:px-4 md:py-3 text-xs sm:text-sm md:text-[15px] font-bold text-slate-800 placeholder-slate-400 outline-none resize-none custom-scrollbar',
                    events: {
                      'input': (e) {
                        final val = (e.target as dynamic)?.value;
                        if (val != null) notifier.updateInput(val);
                        dynamic target = e.target;
                        target.style.height = 'auto';
                        target.style.height = '${target.scrollHeight}px';
                      },
                      'keydown': (e) {
                        dynamic ev = e;
                        if (ev.key == 'Enter' && !ev.shiftKey) {
                          ev.preventDefault();
                          ev.target.value = '';
                          ev.target.style.height = 'auto';
                          notifier.sendMessage();
                        }
                      },
                    },
                    [text(state.inputText)],
                  ),

                  button(
                    type: ButtonType.button,
                    events: {'click': (e) => notifier.sendMessage()},
                    disabled: state.isLoading || state.isPdfKeyLoading || state.inputText.trim().isEmpty,
                    classes:
                    'w-10 h-10 md:w-12 md:h-12 flex-shrink-0 flex items-center justify-center rounded-xl md:rounded-full transition-all duration-300 disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer ${state.inputText.trim().isNotEmpty ? "bg-[#D69A1E] text-white shadow-md hover:bg-[#BD8717] hover:scale-105" : "bg-slate-100 text-slate-400"}',
                    [
                      span(classes: 'text-base md:text-xl ml-0.5 transform -rotate-45', [text('➤')]),
                    ],
                  ),
                ],
              ),
              p(classes: 'text-center text-[9px] md:text-[10px] font-bold text-slate-400 mt-2 md:mt-3 px-2', [
                text('AI can make mistakes. Please verify important information from your book.'),
              ]),
            ]),
          ],
        ),
      ]),
    ]);
  }
}