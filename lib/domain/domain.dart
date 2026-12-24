/// Pure-Dart domain barrel exporting all models, templates, catalogs,
/// validators, repository interfaces, and engines cleanly.
library;

export 'engine/engine_models.dart';
export 'engine/fuel_engine.dart';
export 'engine/maintenance_engine.dart';
export 'models/attachment_ref.dart';
export 'models/backup_bundle.dart';
export 'models/check_item.dart';
export 'models/enums.dart';
export 'models/fuel_log.dart';
export 'models/maintenance_part.dart';
export 'models/maintenance_plan_item.dart';
export 'models/maintenance_record.dart';
export 'models/odometer_log.dart';
export 'models/spare_part_item.dart';
export 'models/user_preferences.dart';
export 'models/vehicle.dart';
export 'models/workshop.dart';
export 'repositories/attachment_repository.dart';
export 'repositories/auth_repository.dart';
export 'repositories/garage_repository.dart';
export 'templates/kia_rio_2012_glp_template.dart';
export 'templates/kia_rio_2012_parts_catalog.dart';
export 'validators/domain_validators.dart';
