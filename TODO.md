# TODO

This file lists pending tasks, improvements, and reminders for the Minidote project.

## Core Functionality

- [ ] Implement `MinidoteServer` as a GenServer
    - [ ] Ensure atomic updates across multiple keys

## CRDTs
- [ ] Add CRDTs from ex6

## General concerns
- [ ] Figure out the vector clock change when 
    - [ ] Starting and first request
    - [ ] Normal request without triggering pending requests
    - [ ] Requests triggering pending requests

## Performance Improvements
- [ ] Find a way to improve map updates on `Db.data` map when doing `update_objects`

## Feature Extension (choose one)

- [ ] Decide on feature extension
- [ ] Implement chosen feature (e.g., crash recovery, dynamic membership)

## Testing

- [ ] Write unit tests for individual CRDT operations
- [ ] Write unit tests type checking functions in crdt_server



## Documentation

- [ ] Fill out `README.md` with setup and usage instructions
- [ ] Acknowledge external sources and AI tools
- [ ] Add type specs and inline docs throughout the codebase

## Deployment & Demos

- [ ] Create sample shell demo using `iex`
---
