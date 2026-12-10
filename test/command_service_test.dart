import 'package:flutter_test/flutter_test.dart';
import 'package:neuro_link/services/command_service.dart';

void main() {
  group('detectIntent', () {
    test('matches whole words only', () {
      expect(CommandService.detectIntent('give me feedback'), isNot('back'));
      expect(CommandService.detectIntent('display settings'), isNot('play'));
      expect(CommandService.detectIntent('go back'), 'back');
      expect(CommandService.detectIntent('Open Learn.'), 'learn');
    });

    test('recognises section and game commands', () {
      expect(CommandService.detectIntent('communicate'), 'communicate');
      expect(CommandService.detectIntent('start the quiz'), 'quiz game');
      expect(CommandService.detectIntent('memory game'), 'memory game');
      expect(CommandService.detectIntent('riddles please'), 'riddle game');
      expect(
        CommandService.detectIntent('navigate to the hospital'),
        'navigate',
      );
      expect(CommandService.detectIntent('stop navigation'), 'stop navigation');
    });

    test('wake word variants', () {
      expect(CommandService.detectIntent('hello neurobot'), 'wake neurobot');
      expect(CommandService.detectIntent('hey neuro bot'), 'wake neurobot');
    });

    test('free text is returned normalised', () {
      expect(CommandService.detectIntent('Mars!'), 'mars');
    });
  });

  group('detectDeviceCommand', () {
    test('parses on/off/toggle', () {
      final on = CommandService.detectDeviceCommand('Turn on the lights');
      expect(on?.deviceId, 'light');
      expect(on?.turnOn, isTrue);

      final off = CommandService.detectDeviceCommand('switch off TV');
      expect(off?.deviceId, 'tv');
      expect(off?.turnOn, isFalse);

      final fan = CommandService.detectDeviceCommand('start the fan');
      expect(fan?.deviceId, 'fan');
      expect(fan?.turnOn, isTrue);

      expect(
        CommandService.detectDeviceCommand('toggle coffee maker')?.turnOn,
        isNull,
      );
      expect(CommandService.detectDeviceCommand('what a lovely day'), isNull);
    });
  });

  test('extractDigits handles words and numbers', () {
    expect(CommandService.extractDigits('3 5 7'), [3, 5, 7]);
    expect(CommandService.extractDigits('three five seven'), [3, 5, 7]);
    expect(CommandService.extractDigits('357'), [3, 5, 7]);
    expect(CommandService.extractDigits('one two nine'), [1, 2, 9]);
  });
}
