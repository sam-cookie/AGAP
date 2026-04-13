import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:agap/features/responder/data/responder_dashboard_data.dart';
import 'package:agap/core/services/weather.dart';
import 'package:agap/features/responder/widgets/incident_status_card.dart';

class ResponderService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<void> signUpResponder({
    required String email,
    required String password,
    required String firstName,
    String? middleName,
    required String lastName,
    required String phone,
    required String employeeIdNumber,
    required String responderRole,
    Uint8List? idImageBytes,
    String? idImageName,
  }) async {
    final authResponse = await _client.auth.signUp(
      email: email,
      password: password,
    );

    final userId = authResponse.user?.id;
    if (userId == null) throw Exception('Account creation failed.');

    try {
      String? idDocumentUrl;
      if (idImageBytes != null && idImageName != null) {
        final path = 'responders/$userId/$idImageName';
        await _client.storage
            .from('verification-documents')
            .uploadBinary(path, idImageBytes);
        idDocumentUrl = path;
      }

      await _client.from('responders').insert({
        'auth_user_id': userId,
        'first_name': firstName,
        'middle_name': middleName,
        'last_name': lastName,
        'phone': phone,
        'email': email,
        'employee_id_number': employeeIdNumber,
        'responder_role': responderRole,
        'id_document_url': idDocumentUrl,
      });
    } catch (e) {
      await _client.auth.admin.deleteUser(userId);
      rethrow;
    }
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  Future<Map<String, dynamic>?> getCurrentResponder() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return null;

    return await _client
        .from('responders')
        .select()
        .eq('auth_user_id', userId)
        .single();
  }

  Future<ResponderDashboardData> getDashboardData() async {
    final row = await getCurrentResponder();
    if (row == null) throw Exception('No responder profile found.');

    final firstName = _stringValue(row['first_name']);
    final middleName = _stringValue(row['middle_name']);
    final lastName = _stringValue(row['last_name']);

    final fullName = [
      firstName,
      if ((middleName ?? '').trim().isNotEmpty) middleName,
      lastName,
    ].join(' ').trim();

    final weatherService = WeatherService();

    Map<String, String> advisory;

    try {
      advisory = await weatherService.getWeatherAdvisory();
    } catch (e) {
      advisory = {
        'title': 'Weather Advisory',
        'message': 'Unable to fetch live weather data.',
      };
    }

    final alerts = await _client
        .from('alerts')
        .select()
        .order('created_at', ascending: false);

    final activeAlerts = alerts
        .where((alert) => (alert['status'] ?? 'pending') != 'resolved')
        .toList();
    final resolvedAlerts = alerts
        .where((alert) => (alert['status'] ?? '') == 'resolved')
        .toList();
    final emergencyDispatch = await _buildEmergencyDispatch(
      activeAlerts.isEmpty ? null : activeAlerts.first,
    );

    return ResponderDashboardData(
      profile: ResponderProfileData(
        name: fullName,
        teamAndStationLabel: 'Team Alpha – Miagao Station',
      ),
      alertSummary: AlertSummaryData(
        activeCount: activeAlerts.length,
        totalCount: alerts.length,
        resolvedCount: resolvedAlerts.length,
      ),
      teamStation: const TeamStationData(
        team: 'Team Alpha',
        station: 'Station 3 - Banwa, Miagao',
      ),
      weatherAdvisory: WeatherAdvisoryData(
        title: advisory['title']!,
        message: advisory['message']!,
      ),
      resolvedAlerts: const [],
      emergencyDispatch: emergencyDispatch,
    );
  }

  Future<EmergencyDispatchData?> _buildEmergencyDispatch(
    Map<String, dynamic>? alert,
  ) async {
    if (alert == null) return null;

    final residentId = _stringValue(alert['resident_id']);
    if (residentId == null || residentId.isEmpty) return null;

    final resident = await _client
        .from('resident')
        .select()
        .eq('id', residentId)
        .maybeSingle();

    if (resident == null) return null;

    final latitude = (alert['latitude'] as num?)?.toDouble() ?? 0;
    final longitude = (alert['longitude'] as num?)?.toDouble() ?? 0;
    final residentName = _buildResidentFullName(resident);
    final address = _buildResidentAddress(resident);
    final age = _buildAgeLabel(_stringValue(resident['birthdate']));
    final alertType = (_stringValue(alert['type']) ?? 'EMERGENCY').toUpperCase();
    final reportedAt = _buildReportedAt(alert);

    return EmergencyDispatchData(
      alertId: _stringValue(alert['id']) ?? '',
      dispatchTitle: 'Emergency Mode',
      locationSummary: address,
      map: EmergencyMapData(
        openMapLabel: 'Open map',
        residentLegendLabel: 'Resident',
        responderLegendLabel: 'You',
        distanceLabel: '',
        initialCenter: MapCoordinate(
          latitude: latitude != 0 ? latitude : 10.6448,
          longitude: longitude != 0 ? longitude : 122.2352,
        ),
        residentPosition: MapCoordinate(
          latitude: latitude,
          longitude: longitude,
        ),
        responderPosition: const MapCoordinate(
          latitude: 0,
          longitude: 0,
        ),
      ),
      resident: ResidentIncidentData(
        category: alertType,
        name: residentName,
        reportedAt: reportedAt,
        gender: _stringValue(resident['sex']) ?? '',
        age: age,
        address: address,
        phone: _stringValue(resident['phone']) ?? '',
        nextOfKin: '',
        nextOfKinContact: '',
        allergies: _stringValue(resident['allergies']) ?? '',
        medications: _stringValue(resident['medications']) ?? '',
        conditionsHistory: _joinMedicalHistory(
          _stringValue(resident['conditions']),
          _stringValue(resident['history']),
        ),
        latitude: latitude,
        longitude: longitude,
        detailsTitle: _stringValue(resident['conditions']) ?? 'MEDICAL INFO',
        details: _buildResidentDetails(resident),
      ),
      incidentStatus: IncidentStatusData(
        status: IncidentProgressStatus.enRoute,
        badgeLabel: 'EN ROUTE',
        title: "YOU'RE EN ROUTE",
        subtitle: "You're on the way. Tap when you arrive.",
        timestampText: 'Dispatch started',
        actionLabel: 'ARRIVED',
      ),
    );
  }

  String _buildResidentFullName(Map<String, dynamic> resident) {
    final firstName = _stringValue(resident['first_name']) ?? '';
    final middleName = _stringValue(resident['middle_name']) ?? '';
    final lastName = _stringValue(resident['last_name']) ?? '';

    return [
      firstName,
      if (middleName.trim().isNotEmpty) middleName,
      lastName,
    ].where((part) => part.trim().isNotEmpty).join(' ').trim();
  }

  String _buildResidentAddress(Map<String, dynamic> resident) {
    return [
      resident['house_no'],
      resident['street'],
      resident['barangay'],
      resident['municipality'],
      resident['city'],
      resident['province'],
      resident['region'],
      resident['postal_code'],
      resident['landmark'],
    ]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join(', ');
  }

  String _buildAgeLabel(String? birthdateText) {
    if (birthdateText == null || birthdateText.isEmpty) return '';

    final birthdate = DateTime.tryParse(birthdateText);
    if (birthdate == null) return '';

    final now = DateTime.now();
    var age = now.year - birthdate.year;
    final hadBirthday = now.month > birthdate.month ||
        (now.month == birthdate.month && now.day >= birthdate.day);
    if (!hadBirthday) age -= 1;

    return age > 0 ? '$age years old' : '';
  }

  String _buildReportedAt(Map<String, dynamic> alert) {
    final createdAt = _stringValue(alert['created_at']);
    if (createdAt != null && createdAt.isNotEmpty) {
      final formatted = _formatReportedAtString(createdAt);
      if (formatted.isNotEmpty) return formatted;
    }

    final timestamp = (alert['timestamp'] as num?)?.toInt();
    if (timestamp != null && timestamp > 0) {
      return _formatReportedAtDateTime(
        DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal(),
      );
    }

    return '';
  }

  String _formatReportedAtString(String createdAt) {
    final parsed = DateTime.tryParse(createdAt)?.toLocal();
    if (parsed == null) return '';
    return _formatReportedAtDateTime(parsed);
  }

  String _formatReportedAtDateTime(DateTime parsed) {
    final hour24 = parsed.hour;
    final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
    final minute = parsed.minute.toString().padLeft(2, '0');
    final meridiem = hour24 >= 12 ? 'PM' : 'AM';
    final month = _monthLabel(parsed.month);

    return '$month ${parsed.day}, ${parsed.year} • $hour12:$minute $meridiem';
  }

  String _monthLabel(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return months[month - 1];
  }

  String _joinMedicalHistory(String? conditions, String? history) {
    return [conditions, history]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join('\n');
  }

  List<ResidentDetailData> _buildResidentDetails(Map<String, dynamic> resident) {
    final details = <ResidentDetailData>[];

    void addDetail(String label, String? value) {
      final trimmed = value?.trim() ?? '';
      if (trimmed.isEmpty) return;
      details.add(ResidentDetailData(label: label, value: trimmed));
    }

    addDetail('Phone', _stringValue(resident['phone']));
    addDetail('Allergies', _stringValue(resident['allergies']));
    addDetail('Medications', _stringValue(resident['medications']));
    addDetail('Conditions', _stringValue(resident['conditions']));
    addDetail('History', _stringValue(resident['history']));

    return details;
  }

  String? _stringValue(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  Future<void> signOut() async {
    await _client.auth.signOut(); 
  }
}
