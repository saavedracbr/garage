/// Pure-Dart domain barrel exporting all models, template, validators,
/// repository interfaces, and maintenance engine symbols cleanly with zero
/// ambiguous exports.
library;

export 'engine/engine_models.dart';
export 'engine/maintenance_engine.dart';
export 'models/backup_bundle.dart';
export 'models/enums.dart';
export 'models/maintenance_part.dart';
export 'models/maintenance_plan_item.dart';
export 'models/maintenance_record.dart';
export 'models/odometer_log.dart';
export 'models/user_preferences.dart';
export 'models/vehicle.dart';
export 'repositories/auth_repository.dart';
export 'repositories/garage_repository.dart';
export 'templates/kia_rio_2012_glp_template.dart';
export 'validators/domain_validators.dart';
