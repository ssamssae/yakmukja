/// 이름 뒤에 붙일 목적격 조사 「을」/「를」을 끝 글자 받침으로 고른다.
///
/// - 한글 완성형 끝: 받침 있음 = 「을」, 없음 = 「를」.
/// - 숫자 끝: 읽는 소리로 고른다(0 영·1 일·3 삼·6 육·7 칠·8 팔 = 「을」,
///   2 이·4 사·5 오·9 구 = 「를」).
/// - 그 밖(영문·기호·빈 이름): 틀린 조사보다 낫도록 「을(를)」을 그대로 돌려준다.
///
/// 「"타이레놀"을(를)」 같은 기계 말투를 없앤다. (T-261206-151)
String objectParticle(String word) {
  if (word.isEmpty) return '을(를)';
  final code = word.runes.last;
  if (code >= 0xAC00 && code <= 0xD7A3) {
    return (code - 0xAC00) % 28 != 0 ? '을' : '를';
  }
  if (code >= 0x30 && code <= 0x39) {
    return '013678'.contains(String.fromCharCode(code)) ? '을' : '를';
  }
  return '을(를)';
}
