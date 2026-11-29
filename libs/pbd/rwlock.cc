/*
 * Copyright (C) 2026 Robin Gareus <robin@gareus.org>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <cassert>
#include <map>

#include "pbd/rwlock.h"

using namespace PBD;

/* Read-lock depth of each RWLock this thread used. The map is only modified
 * by its own thread (insert on first use: one allocation per thread and lock,
 * like upstream's per-lock map); values are atomics because a ReaderLock may
 * be released on another thread. Nodes are never erased (pointers held by
 * ReaderLocks stay valid; depth returns to 0 on release, so an address reused
 * by a new lock starts clean). Leaked, not destroyed: valid during teardown.
 * ponytail: unlike upstream's per-lock map (freed with the lock), entries
 * outlive their lock: a thread's map grows with the distinct lock addresses
 * it ever used (allocator reuse keeps that near the peak number of live
 * locks) and leaks when the thread exits. Erasing at depth 0 would malloc on
 * every RT acquire instead. Upgrade path if a long session shows growth: a
 * registry so ~RWLock erases its entries.
 */
std::atomic<unsigned int>*
RWLock::depth_slot () const
{
	static thread_local std::map<RWLock const*, std::atomic<unsigned int>>* m = new std::map<RWLock const*, std::atomic<unsigned int>>;
	return &m->try_emplace (this, 0u).first->second;
}

/* nested lock: increment only while the depth is > 0 (CAS), so a concurrent
 * cross-thread release to 0 makes us take the real lock instead */
static bool
enter_nested (std::atomic<unsigned int>* d)
{
	unsigned int cur = d->load ();
	while (cur > 0) {
		if (d->compare_exchange_weak (cur, cur + 1)) {
			return true;
		}
	}
	return false;
}

std::atomic<unsigned int>*
RWLock::lock_depth ()
{
	std::atomic<unsigned int>* d = depth_slot ();
	if (!enter_nested (d)) {
		_rw_lock.lock_shared ();
		d->fetch_add (1);
	}
	return d;
}

std::atomic<unsigned int>*
RWLock::trylock_depth ()
{
	std::atomic<unsigned int>* d = depth_slot ();
	if (!enter_nested (d)) {
		if (!_rw_lock.try_lock_shared ()) {
			return 0;
		}
		d->fetch_add (1);
	}
	return d;
}

void
RWLock::unlock_depth (std::atomic<unsigned int>* d)
{
	unsigned int cur = d->load ();
	while (cur > 0) {
		if (d->compare_exchange_weak (cur, cur - 1)) {
			if (cur == 1) {
				_rw_lock.unlock_shared ();
			}
			return;
		}
	}
	/* no depth recorded: raw reader_unlock() on a thread that did not lock
	 * (contract violation). Unlock anyway, as upstream did, rather than leak. */
	assert (0);
	_rw_lock.unlock_shared ();
}

RWLock::RWLock ()
{
}

RWLock::~RWLock ()
{
}

RWLock::ReaderLock::ReaderLock (RWLock& rwlock, RWLock::LockFlags m)
	: _rwlock (rwlock)
	, _locked (false)
	, _depth (0)
{
	switch (m) {
		case Lock:
			acquire ();
			break;
		case TryLock:
			try_acquire ();
			break;
		case NotLock:
			break;
	}
}

RWLock::ReaderLock::~ReaderLock ()
{
	if (_locked) {
		_rwlock.unlock_depth (_depth); // may be destroyed on another thread
	}
}

RWLock::WriterLock::WriterLock (RWLock& rwlock, RWLock::LockFlags m)
	: _rwlock (rwlock)
	, _locked (false)
{
	switch (m) {
		case Lock:
			acquire ();
			break;
		case TryLock:
			try_acquire ();
			break;
		case NotLock:
			break;
	}
}

RWLock::WriterLock::~WriterLock ()
{
	if (_locked) {
		_rwlock.writer_unlock ();
	}
}
