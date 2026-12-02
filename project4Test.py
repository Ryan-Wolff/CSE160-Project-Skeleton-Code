#!/usr/bin/env python
"""Project 4 routed stream-socket echo scenarios. Run with the course Python 2/TOSSIM image."""
import sys
from TestSim import TestSim

def setup(scenarioName):
    """Boot the four-node routed topology and verify routes for this scenario."""
    simulation = TestSim()
    simulation.loadTopo('project4.topo')
    simulation.loadNoise('no_noise.txt')
    simulation.bootAll()
    for channel in (simulation.COMMAND_CHANNEL, simulation.GENERAL_CHANNEL, simulation.ROUTING_CHANNEL,
               simulation.TRANSPORT_CHANNEL, simulation.PROJECT4_SOCKET_CHANNEL, simulation.PROJECT4_APP_CHANNEL):
        simulation.addChannel(channel)
    simulation.runForSeconds(35)
    if scenarioName == 'c':
        simulation.ping(1, 3, 'P4-route-1-to-3')
        simulation.ping(4, 3, 'P4-route-4-to-3')
    else:
        simulation.ping(1, 3, 'P4-route-1-to-3')
        if scenarioName == 'b':
            simulation.ping(1, 4, 'P4-route-1-to-4')
    simulation.runForSeconds(3)
    return simulation

def scenario_a(simulation):
    """Run shared-listener concurrency, pause/resume, close isolation, and reuse."""
    simulation.cmdStreamServer(3, 41)
    simulation.runForSeconds(1)
    simulation.cmdStreamClient(1, 10, 3, 41, 'A')
    simulation.cmdStreamClient(1, 11, 3, 41, 'B')
    simulation.cmdStreamHold(1, 10)
    simulation.runForSeconds(5)                 # establish both before releasing either producer
    simulation.cmdStreamPause(3, 41, 1, 11)
    simulation.cmdStreamStart(1, 10)
    simulation.cmdStreamStart(1, 11)
    simulation.runForSeconds(1000)              # B's receive window closes while A makes progress
    simulation.cmdStreamResume(3, 41, 1, 11)
    simulation.runForSeconds(900)      # drain the paused window and allow bounded packet retries
    simulation.cmdStreamContinue(1, 10)  # A sends a second short line after B has closed
    simulation.runForSeconds(120)      # includes TIME_WAIT cleanup and listener reuse
    simulation.cmdStreamClient(1, 12, 3, 41, 'C')
    simulation.runForSeconds(5)
    simulation.cmdStreamStart(1, 12)
    simulation.runForSeconds(1600)

def scenario_b(simulation):
    """Run one client concurrently against two server nodes on the same port."""
    simulation.cmdStreamServer(3, 41)
    simulation.cmdStreamServer(4, 41)
    simulation.runForSeconds(1)
    simulation.cmdStreamClient(1, 10, 3, 41, 'D')
    simulation.cmdStreamClient(1, 11, 4, 41, 'E')
    simulation.runForSeconds(5)
    simulation.cmdStreamStart(1, 10)
    simulation.cmdStreamStart(1, 11)
    simulation.runForSeconds(1600)

def scenario_c(simulation):
    """Run two clients sharing local port 10 against one paused listener."""
    simulation.cmdStreamServer(3, 41)
    simulation.runForSeconds(1)
    simulation.cmdStreamClient(1, 10, 3, 41, 'F')
    simulation.cmdStreamClient(4, 10, 3, 41, 'G')
    simulation.runForSeconds(5)
    simulation.cmdStreamPause(3, 41, 4, 10)
    simulation.cmdStreamStart(1, 10)
    simulation.cmdStreamStart(4, 10)
    simulation.runForSeconds(800)      # fill node 3's receive buffer while node 1 completes
    simulation.cmdStreamResume(3, 41, 4, 10)
    simulation.runForSeconds(1000)

def main():
    """Select and execute scenario A, B, or C."""
    scenarioName = sys.argv[1] if (len(sys.argv) > 1) else 'a'
    if scenarioName not in ('a', 'b', 'c'):
        raise SystemExit('usage: project4Test.py [a|b|c]')
    simulation = setup(scenarioName)
    if scenarioName == 'a':
        scenario_a(simulation)
    elif scenarioName == 'b':
        scenario_b(simulation)
    elif scenarioName == 'c':
        scenario_c(simulation)

if __name__=='__main__': main()
