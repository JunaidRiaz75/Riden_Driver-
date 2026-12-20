import 'dart:async';
import 'dart:ui' as ui;

import 'package:get/get.dart';
import 'package:riden_driver_app/models/earnings_forecast_view_model.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';

/// What the forecast row shows.
enum ForecastRowState {
  /// First read in flight: a shimmer row the size of the real one.
  loading,

  /// A usable estimate: the row.
  ready,

  /// Nothing to say (the backend has it off, an error, or too little history):
  /// the row is not in the tree.
  none,
}

/// Loads the weekly forecast for the earnings summary's "Forecast this week"
/// row, through the existing [EarningsForecastRepository] (so it shares that
/// repository's five-minute memory with the home forecast card and makes no
/// extra request for it).
///
/// A row that already has data keeps showing it while a refresh runs; only the
/// very first read shows the skeleton.
class EarningsForecastRowController extends GetxController {
  EarningsForecastRowController({
    EarningsForecastRepository? repository,
    String? locale,
  }) : _repository = repository,
       _locale = locale;

  final EarningsForecastRepository? _repository;
  final String? _locale;

  final Rx<ForecastRowState> state = ForecastRowState.loading.obs;
  final Rxn<EarningsForecastViewModel> viewModel = Rxn<EarningsForecastViewModel>();

  bool _loading = false;

  @override
  void onInit() {
    super.onInit();
    unawaited(load());
  }

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    _loading = true;
    try {
      final repo = _repository ?? EarningsForecastRepository.I;
      final forecast = await repo.fetch(force: force);
      if (isClosed) return;
      if (forecast == null || !forecast.hasEstimate) {
        viewModel.value = null;
        state.value = ForecastRowState.none;
        return;
      }
      final locale = await EarningsForecastViewModel.prepareLocale(
        _locale ?? ui.PlatformDispatcher.instance.locale.toString(),
      );
      if (isClosed) return;
      viewModel.value = EarningsForecastViewModel(forecast, locale: locale);
      state.value = ForecastRowState.ready;
    } catch (_) {
      // A quiet extra: never an error on the earnings screen.
      if (!isClosed && viewModel.value == null) state.value = ForecastRowState.none;
    } finally {
      _loading = false;
    }
  }
}
