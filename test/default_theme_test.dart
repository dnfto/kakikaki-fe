import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/data/repository/global_state_repository.dart';
import 'package:kakikaki/app/enums/primary_color_type.dart';

void main() {
  test('the first launch uses blue and a saved theme takes precedence',
      () async {
    final directory = await Directory.systemTemp.createTemp('kakikaki-theme-');
    Hive.init(directory.path);
    Hive.registerAdapter(GlobalStateAdapter());
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    final repository = GlobalStateRepositoryImpl();
    final initial = await repository.loadInitialState(false);
    final palette = Palette();
    expect(initial.primaryColorType, 'blue');
    expect(
        palette
            .theme(initial.primaryColorType.toPrimaryColorType())
            .colorScheme
            .primary,
        Palette.blue50);
    expect(palette.theme().colorScheme.primary, Palette.blue50);
    expect(palette.darkTheme().colorScheme.primary, Palette.blue50);
    expect(palette.theme().colorScheme.secondary, Palette.blue50);
    expect(palette.darkTheme().colorScheme.secondary, Palette.blue50);
    expect(palette.theme(PrimaryColorType.pink).colorScheme.secondary,
        palette.theme(PrimaryColorType.pink).colorScheme.primary);
    expect('unknown'.toPrimaryColorType(), PrimaryColorType.blue);

    await repository.saveState(initial.copyWith(primaryColorType: 'skyBlue'));
    await Hive.close();
    final restored = await GlobalStateRepositoryImpl().loadInitialState(false);
    expect(restored.primaryColorType, 'skyBlue');
    expect(
        palette
            .theme(restored.primaryColorType.toPrimaryColorType())
            .colorScheme
            .primary,
        Palette.skyBlue50);
  });
}
