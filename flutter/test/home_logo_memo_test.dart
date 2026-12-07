import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wasla/features/home/data/home_logo_memo.dart';

void main() {
  test('the home logos survive a restart, and an empty list forgets them', () async {
    SharedPreferences.setMockInitialValues({});
    const memo = HomeLogoMemo();
    expect(await memo.recall(), isEmpty);

    await memo.remember(['https://a/1.png', 'https://a/2.png']);
    expect(await memo.recall(), ['https://a/1.png', 'https://a/2.png']);

    await memo.remember([]);
    expect(await memo.recall(), isEmpty);
  });
}
