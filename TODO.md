# TODO

This file lists pending tasks, improvements, and reminders for the Minidote project.

## Core Functionality


## CRDTs
- [ ] Add CRDTs from ex6

## General concerns
- [ ] Figure out the vector clock change when 
    - [ ] Starting and first request
    - [ ] Normal request without triggering pending requests
    - [ ] Requests triggering pending requests
- [ ] Add error handling for comming effects


## Questions
- [ ] An update should not triggering pending requets be handled?
- [ ] There should not be a pending effects (from other nodes?) because of the rcob?

## Performance Improvements

## Feature Extension (choose one)

- [ ] Decide on feature extension
- [ ] Implement chosen feature (e.g., crash recovery, dynamic membership)

## Dynamic Membership

- [ ] node joining:
    - [ ] ll initialization implementation
    - [ ] old twin new-node update propagation and response protocol
- [ ] node leaving
    - [ ] `node_left` msg propagation

## Testing

- [ ] Write unit tests for individual CRDT operations
- [ ] Write unit tests for type checking functions in crdt_server
- [ ] Write unit tests for crdt_server module
- [ ] Write unit tests for a cluster of crdt_serverd

## Documentation

- [ ] Fill out `README.md` with setup and usage instructions
- [ ] Acknowledge external sources and AI tools
- [ ] Add type specs and inline docs throughout the codebase

## Deployment & Demos

- [ ] Create sample shell demo using `iex`
---

## Design decisions to mention in the report
- [ ] When update_objects, apply the update right away and then skip the rcob-delivered effect received from self
