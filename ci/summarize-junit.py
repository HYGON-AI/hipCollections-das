#!/usr/bin/env python3
# Copyright (c) 2026 Hygon Information Technology Co., Ltd.
# SPDX-License-Identifier: Apache-2.0

"""Write a short CTest JUnit summary to the GitHub job Summary."""

import html
import os
from pathlib import Path
import sys
import xml.etree.ElementTree as ET


report = Path(sys.argv[1])
lines = ['### HCU CTest（gfx938）', '']
if not report.is_file():
    lines.append('CTest 未生成 JUnit XML；请查看失败的作业步骤。')
else:
    try:
        cases = list(ET.parse(report).getroot().iter('testcase'))
    except ET.ParseError:
        lines.append('JUnit XML 无法解析；请下载附件检查。')
    else:
        if not cases:
            lines.append('JUnit XML 中没有测试用例。')
        else:
            failed = [case for case in cases if case.find('failure') is not None]
            errors = [case for case in cases if case.find('error') is not None]
            skipped = [case for case in cases if case.find('skipped') is not None]
            passed = len(cases) - len(failed) - len(errors) - len(skipped)
            lines.extend([
                '| 通过 | 失败 | 错误 | 跳过 | 总数 |',
                '| ---: | ---: | ---: | ---: | ---: |',
                f'| {passed} | {len(failed)} | {len(errors)} | {len(skipped)} | {len(cases)} |',
            ])
            if failed or errors:
                lines.extend(['', '**失败或错误的用例（最多 10 项）：**'])
                for case in (failed + errors)[:10]:
                    name = html.escape(case.get('name', 'unknown').replace('\n', ' '))
                    lines.append(f'- <code>{name}</code>')

artifact_url = os.environ.get('JUNIT_ARTIFACT_URL', '')
if artifact_url:
    lines.extend(['', f'[下载 JUnit XML 报告]({artifact_url})'])
summary = '\n'.join(lines) + '\n'
summary_file = os.environ.get('GITHUB_STEP_SUMMARY')
if summary_file:
    with open(summary_file, 'a', encoding='utf-8') as output:
        output.write(summary)
else:
    sys.stdout.write(summary)
