import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  final id='a'*36;
  test('saved alias cards preserve the full token and reject a foreign or mismatched stored URL', () {
    const url='https://www.mayajaal.online/v/deadbeef?t=9999999999.abcdef0123';
    expect(MayaCatalogReferral.storedAlias({'url':url},'deadbeef'),url);
    expect(MayaCatalogReferral.storedAlias({'url':url},'badc0ffe'),isNull);
    expect(MayaCatalogReferral.storedAlias({'url':'https://evil.example/movie'},'deadbeef'),isNull);
  });
  test('branded aliases accept only a first-party signed URL without extra parameters', () {
    expect(MayaCatalogReferral.isAlias(Uri.parse('https://www.mayajaal.online/v/deadbeef?t=9999999999.abcdef0123')),isTrue);
    for(final value in ['https://evil.example/v/deadbeef?t=9999999999.abcdef0123',
      'https://www.mayajaal.online/v/deadbeef?t=9999999999.abcdef0123&t=9999999999.abcdef0123',
      'https://www.mayajaal.online/v/deadbeef?t=9999999999.abcdef0123&redirect=evil',
      'https://www.mayajaal.online/v/deadbeef']) {
      expect(MayaCatalogReferral.isAlias(Uri.parse(value)),isFalse,reason:value);
    }
  });
  test('versioned catalog reward resolution preserves the source only for its server response', () {
    final source=Uri.parse('https://m1.multimovies.courses/series/sample');
    final data={'success':true,'earningsEnabled':true,'rewardMode':'catalog-watch','source':source.toString(),'playbackUrl':source.toString()};
    expect(MayaCatalogReferral.playback(data,id),source);
    expect(MayaCatalogReferral.playback({...data,'source':'https://evil.example'},id),isNull);
    expect(MayaCatalogReferral.playback({...data,'rewardMode':'unknown'},id),isNull);
  });
  test('HTTPS and app-opening links preserve the same referral across the login gate', () {
    for(final raw in ['https://www.mayajaal.online/cinema-share/$id',
      'https://mayajaal.online/cinema-share/$id','mayajaall://open?catalogReferral=$id']) {
      final uri=Uri.parse(raw);
      expect(MayaCatalogReferral.id(uri),id);
      expect(MayaCatalogSource.isWatchUri(uri),isTrue);
    }
  });
  test('lookalikes, credentials, port changes and amended referral identities are rejected', () {
    for(final raw in ['https://mayajaal.online.evil.test/cinema-share/$id',
      'http://mayajaal.online/cinema-share/$id','https://user@mayajaal.online/cinema-share/$id',
      'https://mayajaal.online:444/cinema-share/$id','https://mayajaal.online/cinema-share/$id?t=anything',
      'https://mayajaal.online/cinema-share/$id#changed','https://mayajaal.online/cinema-share/$id/',
      'mayajaall://open?catalogReferral=$id&v=another','mayajaall://wrong?catalogReferral=$id']) {
      expect(MayaCatalogReferral.id(Uri.parse(raw)),isNull,reason:raw);
    }
  });
  test('payable resolution preserves both signed video token and server-issued referral', () {
    final uri=Uri.parse('https://www.mayajaal.online/v/deadbeef?t=1999999999.abcdef&ref=$id');
    expect(MayaCatalogReferral.playback({'success':true,'earningsEnabled':true,'playbackUrl':'$uri'},id),uri);
    expect(MayaCatalogReferral.issuedId(uri),id);
    // Existing /v/ routing must handle this link, not the referral resolver.
    expect(MayaCatalogReferral.isLink(uri),isFalse);
    expect(MayaCatalogReferral.issuedId(Uri.parse('https://evil.test/v/deadbeef?t=1999999999.abcdef&ref=$id')),isNull);
  });
  test('payable responses cannot silently drop or replace attribution', () {
    for(final target in ['https://www.mayajaal.online/v/deadbeef?t=1999999999.abcdef',
      'https://www.mayajaal.online/v/deadbeef?t=1999999999.abcdef&ref=${'b'*36}',
      'https://evil.test/v/deadbeef?t=1999999999.abcdef&ref=$id',
      'https://www.mayajaal.online/v/deadbeef?t=bad&ref=$id']) {
      expect(MayaCatalogReferral.playback({'success':true,'earningsEnabled':true,'playbackUrl':target},id),isNull);
    }
  });
  test('nonpayable publisher playback must match the approved source without referral loops', () {
    const source='https://www.youtube.com/watch?v=abcdefghijk';
    expect(MayaCatalogReferral.playback({'success':true,'earningsEnabled':false,'source':source,'playbackUrl':source},id),Uri.parse(source));
    expect(MayaCatalogReferral.playback({'success':true,'earningsEnabled':false,'source':source,'playbackUrl':'https://evil.test/'},id),isNull);
    final loop='https://www.mayajaal.online/cinema-share/$id';
    expect(MayaCatalogReferral.playback({'success':true,'earningsEnabled':false,'source':loop,'playbackUrl':loop},id),isNull);
  });
  test('missing success or explicit server eligibility never enables earnings', () {
    expect(MayaCatalogReferral.playback({'playbackUrl':'https://www.mayajaal.online/v/deadbeef'},id),isNull);
    expect(MayaCatalogReferral.playback({'success':true,'earningsEnabled':'true'},id),isNull);
  });
}
