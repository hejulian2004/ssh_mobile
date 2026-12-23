// Unit tests for structured Chinese GitHub Release Notes generation.
import 'dart:io';

import 'package:test/test.dart';

import '../../tool/generate_release_notes.dart';

/// Verifies commit classification, deduplication, fallback behavior, and CLI output.
void main() {
  group('buildReleaseNotes', () {
    test('separates features, bug fixes, and other changes explicitly', () {
      final notes = buildReleaseNotes(
        (
          tag: 'v1.0.2',
          version: '1.0.2',
          buildNumber: 25,
          targetSha: '1237a3977fd6ed687eddb6676ef808be71627b27',
          previousTag: 'v1.0.1',
          prNumber: '106',
          prTitle: 'feat(input-sharing): 支持桌面端后台保活自动重连并修复并发建连会话死锁',
        ),
        const [
          (
            sha: 'e7550db1aaaa',
            subject: 'feat(input-sharing): 支持桌面端后台保活与断链自动重连',
          ),
          (sha: '3c1f17c6bbbb', subject: 'fix(sdk): 修复双端并发直连 Claimed 会话泄漏与死锁'),
          (
            sha: '1237a397cccc',
            subject: 'fix(front)!: 覆写 parse5 至 8.1.1 清除高危项',
          ),
          (sha: '99999999dddd', subject: 'perf(terminal): 减少终端渲染重绘'),
          (
            sha: '88888888eeee',
            subject: 'Merge pull request #106 from org/branch',
          ),
          (sha: '77777777ffff', subject: 'Merge branch main into feat'),
          (sha: '3c1f17c6bbbb', subject: 'fix(sdk): 修复双端并发直连 Claimed 会话泄漏与死锁'),
        ],
      );

      expect(notes, contains('## SSH Mobile v1.0.2'));
      expect(notes, contains('### 新增内容'));
      expect(
        notes,
        contains('- **input-sharing**: 支持桌面端后台保活与断链自动重连 (`e7550db1`)'),
      );
      expect(notes, contains('### 问题修复'));
      expect(
        notes,
        contains('- **sdk**: 修复双端并发直连 Claimed 会话泄漏与死锁 (`3c1f17c6`)'),
      );
      expect(
        notes,
        contains('- **front**: 覆写 parse5 至 8.1.1 清除高危项 (`1237a397`)'),
      );
      expect(notes, contains('### 其他变更'));
      expect(notes, contains('- **terminal**: 减少终端渲染重绘 (`99999999`)'));
      expect(notes, contains('### 关联 PR'));
      expect(
        notes,
        contains('- #106 feat(input-sharing): 支持桌面端后台保活自动重连并修复并发建连会话死锁'),
      );
      expect(notes, contains('基线版本：`v1.0.1`'));
      expect(notes, isNot(contains('Merge pull request')));
      expect(notes, isNot(contains('Merge branch')));
      // Duplicate fix commit appears only once.
      expect('修复双端并发直连 Claimed 会话泄漏与死锁'.allMatches(notes).length, 1);
    });

    test('handles unscoped and non-conventional commit messages cleanly', () {
      final notes = buildReleaseNotes(
        (
          tag: 'v1.0.1',
          version: '1.0.1',
          buildNumber: 1,
          targetSha: 'abcdef123456',
          previousTag: null,
          prNumber: null,
          prTitle: null,
        ),
        const [
          (sha: '111122223333', subject: 'feat: 新增一键重连入口'),
          (sha: '444455556666', subject: 'fix: 修复休眠唤醒卡顿'),
          (sha: '777788889999', subject: 'Update release documentation'),
        ],
      );

      expect(notes, contains('- 新增一键重连入口 (`11112222`)'));
      expect(notes, contains('- 修复休眠唤醒卡顿 (`44445555`)'));
      expect(notes, contains('- Update release documentation (`77778888`)'));
    });

    test('falls back to classifying PR title when commit list is empty', () {
      final notes = buildReleaseNotes((
        tag: 'v1.0.3',
        version: '1.0.3',
        buildNumber: 10,
        targetSha: 'deadbeef0000',
        previousTag: null,
        prNumber: '108',
        prTitle: 'fix(macos): 修复显示器切换后指针错位',
      ), const []);

      expect(notes, contains('### 问题修复'));
      expect(notes, contains('- **macos**: 修复显示器切换后指针错位 (`deadbeef`)'));
      expect(notes, isNot(contains('### 新增内容')));
    });
  });

  group('runGenerateReleaseNotesCli', () {
    test('reads commits file and writes markdown output file', () {
      final tempDir = Directory.systemTemp.createTempSync(
        'release-notes-test-',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final commitsFile = File('${tempDir.path}/commits.tsv')
        ..writeAsStringSync(
          'aaaa1111bbbb\tfeat(ci): 新增自动发版流程\n'
          'cccc2222dddd\tfix(ci): 修复发版版本号递增\n',
        );
      final outputFile = File('${tempDir.path}/notes.md');

      final exitCode = runGenerateReleaseNotesCli([
        '--tag=v1.0.1',
        '--version=1.0.1',
        '--build-number=5',
        '--target-sha=cccc2222dddd',
        '--commits-file=${commitsFile.path}',
        '--output=${outputFile.path}',
      ]);

      expect(exitCode, 0);
      final rendered = outputFile.readAsStringSync();
      expect(rendered, contains('### 新增内容'));
      expect(rendered, contains('新增自动发版流程 (`aaaa1111`)'));
      expect(rendered, contains('### 问题修复'));
      expect(rendered, contains('修复发版版本号递增 (`cccc2222`)'));
    });

    test('reads real git log when commits file is omitted', () {
      final buffer = StringBuffer();
      final exitCode = runGenerateReleaseNotesCli(const [
        '--tag=v1.0.1',
        '--version=1.0.1',
        '--build-number=1',
        '--target-sha=HEAD',
        '--pr-base-sha=HEAD~2',
      ], writeOutput: buffer.write);

      expect(exitCode, 0);
      final rendered = buffer.toString();
      expect(rendered, contains('## SSH Mobile v1.0.1'));
      expect(rendered, contains('### 构建与安装说明'));
    });

    test('fails with usage code on missing required or unknown arguments', () {
      final errors = <String>[];
      expect(
        runGenerateReleaseNotesCli(const ['--unknown'], writeError: errors.add),
        64,
      );
      expect(errors.last, contains('Unknown argument'));

      expect(
        runGenerateReleaseNotesCli(const [
          '--tag=v1.0.1',
        ], writeError: errors.add),
        64,
      );
      expect(errors.last, contains('Missing required'));
    });
  });
}
