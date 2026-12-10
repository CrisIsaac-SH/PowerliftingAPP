import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timeago/timeago.dart' as timeago;

class ForumThreadScreen extends StatefulWidget {
  final Map<String, dynamic> post;

  const ForumThreadScreen({super.key, required this.post});

  @override
  State<ForumThreadScreen> createState() => _ForumThreadScreenState();
}

class _ForumThreadScreenState extends State<ForumThreadScreen> {
  final _replyController = TextEditingController();
  final _replyFocus = FocusNode();
  List<Map<String, dynamic>> _comments = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _replyingToId;
  String? _replyingToName;

  @override
  void initState() {
    super.initState();
    _fetchComments();
  }

  @override
  void dispose() {
    _replyController.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  Future<void> _fetchComments() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final response = await Supabase.instance.client
          .from('forum_comments')
          .select(
            'id, post_id, user_id, parent_comment_id, content, created_at, profiles(full_name)',
          )
          .eq('post_id', widget.post['id'])
          .order('created_at');
      if (!mounted) return;
      setState(() {
        _comments = List<Map<String, dynamic>>.from(response);
        _loading = false;
      });
    } catch (error) {
      debugPrint('Error al cargar comentarios: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'No se pudo cargar la conversación. Verifica la configuración del foro.';
      });
    }
  }

  Future<void> _sendReply() async {
    final content = _replyController.text.trim();
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (content.isEmpty || userId == null || _sending) return;

    setState(() => _sending = true);
    try {
      await Supabase.instance.client.from('forum_comments').insert({
        'post_id': widget.post['id'],
        'user_id': userId,
        'parent_comment_id': _replyingToId,
        'content': content,
      });
      _replyController.clear();
      _cancelReplyTarget();
      await _fetchComments();
    } on PostgrestException catch (error) {
      _showError(error.message);
    } catch (_) {
      _showError('No se pudo publicar la respuesta. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  void _selectReplyTarget(Map<String, dynamic> comment) {
    setState(() {
      _replyingToId = comment['id'].toString();
      _replyingToName = _author(comment);
    });
    _replyFocus.requestFocus();
  }

  void _cancelReplyTarget() {
    if (!mounted) return;
    setState(() {
      _replyingToId = null;
      _replyingToName = null;
    });
  }

  String _author(Map<String, dynamic> item) {
    return item['profiles']?['full_name']?.toString() ?? 'Usuario anónimo';
  }

  String _relativeDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    return date == null ? '' : timeago.format(date, locale: 'es');
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final roots = _comments
        .where((comment) => comment['parent_comment_id'] == null)
        .toList();

    return Scaffold(
      backgroundColor: const Color(0xFF252525),
      appBar: AppBar(
        backgroundColor: const Color(0xFF180A0A),
        foregroundColor: Colors.white,
        title: const Text('Conversación'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: Colors.orangeAccent,
                onRefresh: _fetchComments,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    _PostHeader(post: post, author: _author(post)),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        const Icon(
                          Icons.forum_outlined,
                          size: 18,
                          color: Colors.orangeAccent,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${_comments.length} ${_comments.length == 1 ? 'respuesta' : 'respuestas'}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: Colors.orangeAccent,
                          ),
                        ),
                      )
                    else if (_error != null)
                      _ErrorCard(message: _error!, onRetry: _fetchComments)
                    else if (roots.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Text(
                            'Sé la primera persona en responder.',
                            style: TextStyle(color: Colors.white54),
                          ),
                        ),
                      )
                    else
                      for (final comment in roots) ...[
                        _CommentCard(
                          comment: comment,
                          author: _author(comment),
                          date: _relativeDate(comment['created_at']),
                          onReply: () => _selectReplyTarget(comment),
                        ),
                        for (final reply in _comments.where(
                          (item) =>
                              item['parent_comment_id']?.toString() ==
                              comment['id'].toString(),
                        ))
                          Padding(
                            padding: const EdgeInsets.only(left: 28),
                            child: _CommentCard(
                              comment: reply,
                              author: _author(reply),
                              date: _relativeDate(reply['created_at']),
                              compact: true,
                              onReply: () => _selectReplyTarget(comment),
                            ),
                          ),
                      ],
                  ],
                ),
              ),
            ),
            _buildComposer(),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        _replyingToId == null ? 10 : 6,
        12,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF1E1E1E),
        border: Border(top: BorderSide(color: Colors.white12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_replyingToId != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Respondiendo a $_replyingToName',
                    style: const TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 12,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _cancelReplyTarget,
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _replyController,
                  focusNode: _replyFocus,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 3000,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Escribe una respuesta...',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: const Color(0xFF303030),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sending ? null : _sendReply,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.orangeAccent,
                  foregroundColor: Colors.black,
                ),
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostHeader extends StatelessWidget {
  final Map<String, dynamic> post;
  final String author;

  const _PostHeader({required this.post, required this.author});

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(post['created_at']?.toString() ?? '');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF2C2C2C),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.orangeAccent.withAlpha(80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            post['category']?.toString() ?? 'General',
            style: const TextStyle(
              color: Colors.orangeAccent,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            post['title']?.toString() ?? '',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            post['content']?.toString() ?? '',
            style: const TextStyle(color: Colors.white70, height: 1.45),
          ),
          const SizedBox(height: 16),
          Text(
            '$author${date == null ? '' : ' · ${timeago.format(date, locale: 'es')}'}',
            style: const TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _CommentCard extends StatelessWidget {
  final Map<String, dynamic> comment;
  final String author;
  final String date;
  final VoidCallback onReply;
  final bool compact;

  const _CommentCard({
    required this.comment,
    required this.author,
    required this.date,
    required this.onReply,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: compact ? const Color(0xFF292929) : const Color(0xFF303030),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  radius: 14,
                  backgroundColor: Color(0xFF4A2A20),
                  child: Icon(
                    Icons.person,
                    size: 16,
                    color: Colors.orangeAccent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    author,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  date,
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              comment['content']?.toString() ?? '',
              style: const TextStyle(color: Colors.white70, height: 1.35),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onReply,
                icon: const Icon(Icons.reply, size: 16),
                label: const Text('Responder'),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.orangeAccent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF3A2424),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(message, style: const TextStyle(color: Colors.white70)),
            TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}
