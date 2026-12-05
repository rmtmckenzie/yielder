import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/fixes/add_on_dispose_fix.dart';
import 'src/fixes/add_ticker_mixin_fix.dart';
import 'src/fixes/use_props_in_build_fix.dart';
import 'src/rules/avoid_inherited_lookup_in_setup.dart';
import 'src/rules/avoid_outer_capture_in_yield_builder.dart';
import 'src/rules/avoid_watch_in_yield_state.dart';
import 'src/rules/invalid_set_state.dart';
import 'src/rules/missing_or_duplicate_build.dart';
import 'src/rules/missing_ticker_mixin.dart';
import 'src/rules/prefer_props_in_build.dart';
import 'src/rules/undisposed_resource.dart';

/// Entry point discovered by the Dart Analysis Server when `yielder_lint` is
/// enabled in `analysis_options.yaml`.
final plugin = YielderLintPlugin();

class YielderLintPlugin extends Plugin {
  @override
  String get name => 'yielder_lint';

  @override
  void register(PluginRegistry registry) {
    registry.registerWarningRule(UndisposedResourceRule());
    registry.registerWarningRule(AvoidInheritedLookupInSetupRule());
    registry.registerWarningRule(MissingOrDuplicateBuildRule());
    registry.registerWarningRule(AvoidWatchInYieldStateRule());
    registry.registerWarningRule(MissingTickerMixinRule());
    registry.registerWarningRule(PreferPropsInBuildRule());
    registry.registerWarningRule(InvalidSetStateRule());
    registry.registerWarningRule(AvoidOuterCaptureInYieldBuilderRule());

    registry.registerFixForRule(
      UndisposedResourceRule.code,
      AddOnDisposeFix.new,
    );
    registry.registerFixForRule(
      MissingTickerMixinRule.code,
      AddTickerMixinFix.new,
    );
    registry.registerFixForRule(
      PreferPropsInBuildRule.code,
      UsePropsInBuildFix.new,
    );
  }
}
