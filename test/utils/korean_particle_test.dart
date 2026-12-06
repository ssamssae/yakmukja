import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/utils/korean_particle.dart';

/// 약 이름 끝 글자 받침에 맞춰 「을」/「를」을 고른다. 한글·숫자가 아닌 끝은
/// 억지로 고르지 않고 「을(를)」을 그대로 쓴다. (T-261206-151)
void main() {
  group('objectParticle — 받침 있는 한글 끝 = 「을」', () {
    for (final name in ['타이레놀', '비타민', '유산균', '아스피린', '감기약', '루테인', '마그네슘']) {
      test('$name → 을', () => expect(objectParticle(name), '을'));
    }
  });

  test('받침 없는 한글 끝 = 「를」: 코코아 → 를', () {
    expect(objectParticle('코코아'), '를');
  });

  group('objectParticle — 숫자 끝은 읽는 소리로 고른다', () {
    test('오메가3(삼) → 을', () => expect(objectParticle('오메가3'), '을'));
    test('혈압약2(이) → 를', () => expect(objectParticle('혈압약2'), '를'));

    // 0 영 · 1 일 · 3 삼 · 6 육 · 7 칠 · 8 팔 = 받침 있음.
    // 2 이 · 4 사 · 5 오 · 9 구 = 받침 없음.
    const expected = {
      '0': '을',
      '1': '을',
      '2': '를',
      '3': '을',
      '4': '를',
      '5': '를',
      '6': '을',
      '7': '을',
      '8': '을',
      '9': '를',
    };
    expected.forEach((digit, particle) {
      test('약$digit → $particle', () {
        expect(objectParticle('약$digit'), particle);
      });
    });
  });

  group('objectParticle — 한글·숫자가 아닌 끝은 「을(를)」 그대로', () {
    test('Vitamin C → 을(를)', () {
      expect(objectParticle('Vitamin C'), '을(를)');
    });
    test('빈 이름 → 을(를)', () => expect(objectParticle(''), '을(를)'));
  });
}
