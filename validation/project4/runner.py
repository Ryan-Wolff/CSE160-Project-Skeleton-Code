#!/usr/bin/env python
"""Run one Project 4 demonstration, assert its evidence, and save a short log."""
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
LOG_DIR = os.path.join(os.path.dirname(__file__), 'logs')


def matches(logText, pattern):
    """Return all multiline matches for one evidence pattern."""
    return list(re.finditer(pattern, logText, re.M))


def require(checks, logText, label, pattern, count=1):
    """Record whether a pattern appears at least count times."""
    found = matches(logText, pattern)
    checks.append((label, len(found) >= count))


def require_order(checks, logText, label, patterns):
    """Record whether each pattern appears in the requested order."""
    positions = [re.search(pattern, logText) for pattern in patterns]
    checks.append((label, all(positions) and
                   all(positions[lineIndex].start() < positions[lineIndex + 1].start()
                       for lineIndex in range(len(positions) - 1))))


def scenario_checks(scenarioName, logText):
    """Evaluate the required evidence checks for scenario A, B, or C."""
    checks = []
    if scenarioName == 'a':
        require(checks, logText, 'route ping 1 to 3', r'Node 1 received ping reply from 3: P4-route-1-to-3')
        require(checks, logText, 'two same-listener accepts', r'ACCEPT local=3:41 remote=1:1[01]', 2)
        acceptedDescriptors = re.findall(r'node=3 fd=(\d+) ACCEPT local=3:41 remote=1:1[01]', logText)
        checks.append(('same listener returned distinct descriptors', len(set(acceptedDescriptors)) >= 2))
        require(checks, logText, 'three client echo completions', r'ECHO_OK bytes=', 3)
        require(checks, logText, 'server echoes 256-byte streams', r'SERVER_RESULT .*received=256 echoAccepted=256 status=OK', 2)
        require(checks, logText, 'held stream echoes its second message', r'SERVER_RESULT .*received=260 echoAccepted=260 status=OK')
        require(checks, logText, 'four-byte close-isolation message', r'SECOND_MESSAGE_OK bytes=4')
        require(checks, logText, 'listener capacity reused by client C', r'ACCEPT local=3:41 remote=1:12')
        require(checks, logText, 'paused connection reaches a zero window', r'node=3 3:41<-1:11 ACK_TX .*wnd=0')
        require(checks, logText, 'unpaused client reads all 256 while pause is active', r'node=1 fd=0 ECHO_READ .*total=256')
        require(checks, logText, 'pause resumes after the window fills', r'STREAM_RESUME local=3:41 peer=1:11')
        require_order(checks, logText, 'pause, full receive window, other stream progress, resume',
                      [r'APP_READ_PAUSED remote=1:11', r'node=3 3:41<-1:11 ACK_TX .*wnd=0',
                       r'node=1 fd=0 ECHO_READ .*total=256', r'STREAM_RESUME local=3:41 peer=1:11'])
        require(checks, logText, 'third connection completes after capacity reuse', r'ECHO_OK bytes=256 close=complete', 2)
    elif scenarioName == 'b':
        require(checks, logText, 'route pings 1 to both servers', r'Node 1 received ping reply from 3: P4-route-1-to-3')
        require(checks, logText, 'route pings 1 to both servers', r'Node 1 received ping reply from 4: P4-route-1-to-4')
        require(checks, logText, 'server 3 accepted node 1 port 10', r'ACCEPT local=3:41 remote=1:10')
        require(checks, logText, 'server 4 accepted node 1 port 11', r'ACCEPT local=4:41 remote=1:11')
        require(checks, logText, 'both servers echoed 256 bytes', r'SERVER_RESULT .*received=256 echoAccepted=256 status=OK', 2)
        require(checks, logText, 'both clients closed successfully', r'ECHO_OK bytes=256 close=complete', 2)
    else:
        require(checks, logText, 'route ping 1 to 3', r'Node 1 received ping reply from 3: P4-route-1-to-3')
        require(checks, logText, 'route ping 4 to 3', r'Node 4 received ping reply from 3: P4-route-4-to-3')
        require(checks, logText, 'same local port accepted from node 1', r'ACCEPT local=3:41 remote=1:10')
        require(checks, logText, 'same local port accepted from node 4', r'ACCEPT local=3:41 remote=4:10')
        acceptedDescriptors = re.findall(r'node=3 fd=(\d+) ACCEPT local=3:41 remote=[14]:10', logText)
        checks.append(('shared listener returned distinct descriptors', len(set(acceptedDescriptors)) >= 2))
        require(checks, logText, 'both servers echoed 256 bytes', r'SERVER_RESULT .*received=256 echoAccepted=256 status=OK', 2)
        require(checks, logText, 'both clients closed successfully', r'ECHO_OK bytes=256 close=complete', 2)
        require(checks, logText, 'paused connection reaches a zero window', r'node=3 3:41<-4:10 ACK_TX .*wnd=0')
        require(checks, logText, 'node 1 completes while node 4 is paused', r'node=1 fd=0 ECHO_OK bytes=256 close=complete')
        require(checks, logText, 'pause resumes after the window fills', r'STREAM_RESUME local=3:41 peer=4:10')
        require_order(checks, logText, 'pause, full receive window, node 1 completion, resume',
                      [r'APP_READ_PAUSED remote=4:10', r'node=3 3:41<-4:10 ACK_TX .*wnd=0',
                       r'node=1 fd=0 ECHO_OK bytes=256 close=complete',
                       r'STREAM_RESUME local=3:41 peer=4:10'])
    if scenarioName == 'a':
        require_order(checks, logText, 'sibling closes before the held stream sends its short message',
                      [r'node=1 fd=1 ECHO_OK bytes=256 close=complete',
                       r'SECOND_MESSAGE_OK bytes=4', r'node=1 fd=0 ECHO_OK bytes=260 close=complete'])
        client_c_connect = re.search(r'CONNECTING local=1:12 remote=3:41', logText)
        client_c_accept = re.search(r'ACCEPT local=3:41 remote=1:12', logText)
        echo_completions = list(re.finditer(r'ECHO_OK bytes=256 close=complete', logText))
        checks.append(('listener capacity is reused for client C',
                       bool(client_c_connect and client_c_accept and len(echo_completions) >= 2
                            and client_c_connect.start() < client_c_accept.start()
                            and echo_completions[-1].start() > client_c_accept.start())))

    client_streams = [('node=1 fd=0', 'node=1 fd=1')] if scenarioName in ('a', 'b') else [('node=1 fd=0', 'node=4 fd=0')]
    for pair in client_streams:
        first_done = re.search(r'ECHO_OK ', logText)
        if not first_done:
            checks.append(('both streams make progress before first completion', False))
            continue
        before = logText[:first_done.start()]
        checks.append(('both streams make progress before first completion',
                       bool(re.search(pair[0] + r' WRITE requested=', before)
                            and re.search(pair[1] + r' WRITE requested=', before))))

    servers = 2 if scenarioName == 'b' else 1
    for label, pattern in [
        ('invalid descriptor result', r'API invalid-fd read=-2 expected=-2'),
        ('empty accept would-block result', r'API accept-empty=-1 expected=-1'),
        ('occupied bind result', r'API occupied-bind=-4 expected=-4'),
        ('descriptor exhaustion result', r'API descriptor-exhaustion=255 expected=255')]:
        require(checks, logText, label, pattern, servers)
    require(checks, logText, 'would-block distinguished from EOF', r'OPEN_READ would-block')
    require(checks, logText, 'EOF reported after buffered bytes drain', r'EOF after-drain', 2 if scenarioName == 'a' else 2)
    require(checks, logText, 'message newline boundary parsed at 256 bytes', r'MESSAGE_BOUNDARY bytes=256', 2)
    require(checks, logText, '7-byte client read capacity used', r'ECHO_READ capacity=7')
    require(checks, logText, '19-byte client read capacity used', r'ECHO_READ capacity=19')
    checks.append(('no echo mismatches or premature EOF',
                   not re.search(r'ECHO_FAIL|ECHO_MISMATCH|EARLY_EOF|SERVER_RESULT .*status=FAIL', logText)))
    # Require a strictly smaller accepted prefix, not merely any positive write.
    partial = any(int(match.group(2)) < int(match.group(1)) for match in
                  re.finditer(r'(?:WRITE|ECHO_WRITE) requested=(\d+) accepted=(\d+)', logText))
    checks.append(('partial positive write observed', partial))
    return checks


def evidence_lines(scenarioName, lines):
    """Select concise evidence lines for the human-readable scenario log."""
    selected = set()
    wanted = re.compile(r'(received ping reply|API (?:invalid-fd|occupied-bind|accept-empty|descriptor-exhaustion)| LISTEN | CONNECTING | ESTABLISHED | ACCEPT |APP_READ_PAUSED|STREAM_RESUME|MESSAGE_BOUNDARY|EOF after-drain|SERVER_RESULT|SECOND_MESSAGE_OK|ECHO_OK|CLEANUP .*TIME_WAIT expired)')
    for lineIndex, line in enumerate(lines):
        if wanted.search(line):
            selected.add(lineIndex)
    zero_window = re.compile(r'ACK_TX .*wnd=0')
    for lineIndex, line in enumerate(lines):
        if zero_window.search(line):
            selected.add(lineIndex)
            break
    # One initial write per participating client, plus one deliberately partial write.
    client_ids = [('node=1 fd=0', 'node=1 fd=1')] if scenarioName in ('a', 'b') else [('node=1 fd=0', 'node=4 fd=0')]
    for pair in client_ids:
        for identity in pair:
            for lineIndex, line in enumerate(lines):
                if identity in line and ' WRITE requested=' in line:
                    selected.add(lineIndex)
                    break
    for lineIndex, line in enumerate(lines):
        match = re.search(r'(?:WRITE|ECHO_WRITE) requested=(\d+) accepted=(\d+)', line)
        if match and int(match.group(2)) < int(match.group(1)):
            selected.add(lineIndex)
            break
    for pattern in [r'ECHO_READ capacity=7', r'ECHO_READ capacity=19', r'ECHO_READ .*total=256']:
        for lineIndex, line in enumerate(lines):
            if re.search(pattern, line):
                selected.add(lineIndex)
                break
    return [lines[lineIndex].rstrip() for lineIndex in sorted(selected)]


def main(scenarioName):
    """Run one scenario, save its output, and print its validation results."""
    if scenarioName not in ('a', 'b', 'c'):
        raise SystemExit('scenario must be a, b, or c')
    if not os.path.isdir(LOG_DIR):
        os.makedirs(LOG_DIR)
    full_path = os.path.join(LOG_DIR, 'scenario-' + scenarioName + '.full.log')
    evidence_path = os.path.join(LOG_DIR, 'scenario-' + scenarioName + '.log')
    command = [sys.executable, 'project4Test.py', scenarioName]
    print 'Running:', ' '.join(command)
    with open(full_path, 'w') as output:
        result = subprocess.call(command, cwd=ROOT, stdout=output, stderr=subprocess.STDOUT)
    logText = open(full_path, 'r').read()
    checks = scenario_checks(scenarioName, logText)
    status = 'PASS' if result == 0 and all(ok for label, ok in checks) else 'FAIL'
    header = ['Project 4 Scenario %s - %s' % (scenarioName.upper(), status),
              'Command: python project4Test.py %s' % scenarioName,
              'Full simulator output: scenario-%s.full.log' % scenarioName,
              '', 'Checks:']
    header += ['%s %s' % ('PASS' if ok else 'FAIL', label) for label, ok in checks]
    header += ['', 'Selected simulator evidence:']
    excerpt = evidence_lines(scenarioName, logText.splitlines())
    with open(evidence_path, 'w') as evidence:
        evidence.write('\n'.join(header + excerpt) + '\n')
    for label, ok in checks:
        print '  %s %s' % ('PASS' if ok else 'FAIL', label)
    print 'Result:', status
    print 'Evidence:', evidence_path
    print 'Full log:', full_path
    if result != 0 or status != 'PASS':
        sys.exit(1)

