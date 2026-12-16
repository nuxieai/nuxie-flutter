class ExperienceRef {
  const ExperienceRef({required this.experienceId, this.experienceVersion});

  final String experienceId;
  final String? experienceVersion;
}

class NuxieAppAction {
  NuxieAppAction({
    required this.name,
    required this.experience,
    Map<String, Object>? payload,
  }) : payload = payload == null ? null : Map.unmodifiable(payload);

  final String name;
  final Map<String, Object>? payload;
  final ExperienceRef experience;
}
