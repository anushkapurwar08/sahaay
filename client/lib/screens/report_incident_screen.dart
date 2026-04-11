import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import '../services/location_service.dart';
import '../services/community_service.dart';
import 'create_post_screen.dart';

class ReportIncidentScreen extends StatefulWidget {
  const ReportIncidentScreen({super.key});
  @override
  State<ReportIncidentScreen> createState() => _ReportIncidentScreenState();
}

class _ReportIncidentScreenState extends State<ReportIncidentScreen> {
  int _selectedIncident = -1; // -1 = nothing selected yet
  bool _anonymous = true;
  bool _submitting = false;
  bool _submitted = false;
  String? _submittedIncidentType;
  Position? _position;
  bool _locationError = false;
  final _noteController = TextEditingController();

  final List<Map<String, dynamic>> _incidentTypes = [
    {'label': 'Harassment',      'icon': Icons.warning_amber_rounded,   'intensity': 0.8},
    {'label': 'Theft',           'icon': Icons.money_off_rounded,        'intensity': 0.9},
    {'label': 'Unsafe Area',     'icon': Icons.location_off_outlined,    'intensity': 0.5},
    {'label': 'Other',           'icon': Icons.more_horiz_rounded,       'intensity': 0.3},
  ];

  @override
  void initState() {
    super.initState();
    _fetchLocation();
  }

  Future<void> _fetchLocation() async {
    final pos = await LocationService().getCurrentPosition();
    if (mounted) {
      setState(() {
        _position = pos;
        _locationError = pos == null;
      });
    }
  }

  Future<void> _submit() async {
    if (_selectedIncident == -1) {
      _showSnack('Please select an incident type');
      return;
    }
    if (_position == null) {
      _showSnack('Location unavailable — please enable GPS');
      return;
    }

    setState(() => _submitting = true);

    await FirebaseFirestore.instance.collection('incidents').add({
      'type': _incidentTypes[_selectedIncident]['label'],
      'description': _noteController.text.trim(),
      'lat': _position!.latitude,
      'lng': _position!.longitude,
      'timestamp': FieldValue.serverTimestamp(),
      'anonymous': _anonymous,
      'intensity': _incidentTypes[_selectedIncident]['intensity'],
    });

    if (mounted) {
      setState(() {
        _submitting = false;
        _submitted = true;
        _submittedIncidentType = _incidentTypes[_selectedIncident]['label'] as String;
      });
    }

    // Auto-reset after 2.5s
    await Future.delayed(const Duration(milliseconds: 2500));
    if (mounted) {
      setState(() {
        _submitted = false;
        _selectedIncident = -1;
        _noteController.clear();
      });
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: const Color(0xFF0F172A),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Report',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 18,
            fontWeight: FontWeight.w600,
          )),
        backgroundColor: const Color(0xFFF8FAFC),
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: _submitted ? _buildSuccessState() : _buildForm(),
    );
  }

  Widget _buildSuccessState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle_rounded,
                color: Color(0xFF16A34A), size: 64),
            const SizedBox(height: 16),
            const Text(
              'Report submitted',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Thank you for keeping the community safe.',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 14),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            // CTA to share in community
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withOpacity(0.05),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFDC2626).withOpacity(0.15),
                ),
              ),
              child: Column(
                children: [
                  const Text(
                    'Want to warn others?',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Share your experience on the community feed so neighbours can stay alert.',
                    style: TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 13,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => _openCreatePost(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Post to Community',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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

  void _openCreatePost() {
    // Find the GPS-suggested community or default to delhi
    String defaultCommunityId = 'delhi';
    if (_position != null) {
      final suggestion = CommunityService()
          .suggestByLocation(_position!.latitude, _position!.longitude);
      if (suggestion != null) {
        defaultCommunityId = suggestion.id;
      }
    }

    // Pre-fill content based on incident type
    final type = _submittedIncidentType ?? 'Incident';
    final note = _noteController.text.trim();
    final prefill = note.isNotEmpty
        ? '$type reported nearby. $note'
        : '$type reported nearby. Stay alert.';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PrefilledCreatePost(
          communityId: defaultCommunityId,
          prefillContent: prefill,
        ),
      ),
    );
  }

  Widget _buildForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          // Step 1 — Incident type
          const Text('What happened?',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            )),
          const SizedBox(height: 12),

          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 2.8,
            children: List.generate(_incidentTypes.length, (i) {
              final selected = _selectedIncident == i;
              return GestureDetector(
                onTap: () => setState(() => _selectedIncident = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFDC2626).withOpacity(0.08)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF0F172A).withOpacity(0.1),
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _incidentTypes[i]['icon'] as IconData,
                        size: 18,
                        color: selected
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF0F172A).withOpacity(0.5),
                      ),
                      const SizedBox(width: 8),
                      Text(_incidentTypes[i]['label'],
                        style: TextStyle(
                          color: selected
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0F172A).withOpacity(0.7),
                          fontSize: 13,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        )),
                    ],
                  ),
                ),
              );
            }),
          ),

          const SizedBox(height: 24),

          // Step 2 — Location (auto)
          const Text('Location',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            )),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _locationError
                    ? const Color(0xFFDC2626).withOpacity(0.3)
                    : const Color(0xFF0F172A).withOpacity(0.1)),
            ),
            child: Row(children: [
              Icon(
                _locationError
                    ? Icons.location_off_outlined
                    : Icons.my_location_rounded,
                size: 18,
                color: _locationError
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF16A34A),
              ),
              const SizedBox(width: 10),
              Text(
                _locationError
                    ? 'Location unavailable — enable GPS'
                    : _position != null
                        ? 'Using your current location'
                        : 'Detecting location...',
                style: TextStyle(
                  color: _locationError
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF0F172A).withOpacity(0.6),
                  fontSize: 13,
                ),
              ),
              if (_locationError) ...[
                const Spacer(),
                GestureDetector(
                  onTap: _fetchLocation,
                  child: const Text('Retry',
                    style: TextStyle(
                      color: Color(0xFFDC2626),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    )),
                ),
              ],
            ]),
          ),

          const SizedBox(height: 24),

          // Step 3 — Optional note
          const Text('Add a note (optional)',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            )),
          const SizedBox(height: 10),

          TextField(
            controller: _noteController,
            maxLines: 3,
            style: const TextStyle(
              color: Color(0xFF0F172A), fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Brief description...',
              hintStyle: TextStyle(
                color: const Color(0xFF0F172A).withOpacity(0.3),
                fontSize: 14,
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.all(14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: const Color(0xFF0F172A).withOpacity(0.1)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: const Color(0xFF0F172A).withOpacity(0.1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFDC2626)),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Step 4 — Anonymous toggle
          GestureDetector(
            onTap: () => setState(() => _anonymous = !_anonymous),
            child: Row(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 20, height: 20,
                decoration: BoxDecoration(
                  color: _anonymous ? const Color(0xFF0F172A) : Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFF0F172A).withOpacity(0.3)),
                ),
                child: _anonymous
                    ? const Icon(Icons.check_rounded,
                        color: Colors.white, size: 14)
                    : null,
              ),
              const SizedBox(width: 10),
              const Text('Submit anonymously',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 14,
                )),
            ]),
          ),

          const SizedBox(height: 28),

          // Submit
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _submitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                disabledBackgroundColor: const Color(0xFFDC2626).withOpacity(0.4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              child: _submitting
                  ? const SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2))
                  : const Text('Submit Report',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      )),
            ),
          ),

          const SizedBox(height: 16),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }
}

// ─── Helper: open CreatePostScreen with a pre-filled report ──────────────────

class _PrefilledCreatePost extends StatefulWidget {
  const _PrefilledCreatePost({
    required this.communityId,
    required this.prefillContent,
  });
  final String communityId;
  final String prefillContent;

  @override
  State<_PrefilledCreatePost> createState() =>
      _PrefilledCreatePostState();
}

class _PrefilledCreatePostState extends State<_PrefilledCreatePost> {
  final _svc = CommunityService();
  List<String> _followedIds = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _svc.watchFollowedCommunities().first.then((ids) async {
      if (!mounted) return;
      // Silently follow the suggested community if not already following
      if (!ids.contains(widget.communityId)) {
        await _svc.followCommunity(widget.communityId);
        ids = [...ids, widget.communityId];
      }
      if (mounted) {
        setState(() {
          _followedIds = ids;
          _loaded = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(
        backgroundColor: Color(0xFFF8FAFC),
        body:
            Center(child: CircularProgressIndicator(color: Color(0xFFDC2626))),
      );
    }
    return CreatePostScreen(
      preSelectedCommunityId: widget.communityId,
      followedIds: _followedIds,
      initialContent: widget.prefillContent,
    );
  }
}