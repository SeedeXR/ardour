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

#pragma once

#include <atomic>
#include <shared_mutex>

#include "pbd/libpbd_visibility.h"

namespace PBD
{

class LIBPBD_API RWLock
{
public:
	enum LockFlags {
		Lock,
		NotLock,
		TryLock
	};

	class ReaderLock;
	class WriterLock;

	RWLock ();
	~RWLock ();

	/* Reader locks are recursive per thread: a thread that already holds a
	 * read-lock never blocks behind a waiting writer (libc++'s shared_mutex is
	 * writer-preferring, a nested lock_shared() would deadlock).
	 * The depth lives in the calling thread's own storage (rwlock.cc) as an
	 * atomic: no lock is shared between readers, so reader_trylock() fails
	 * only on writer contention and no reader path waits on bookkeeping.
	 * Raw reader_lock()/reader_unlock() must pair on one thread; ReaderLock
	 * may be released on another thread (it keeps a pointer to the depth). */
	void reader_lock () { lock_depth (); }
	bool reader_trylock () { return trylock_depth () != 0; }
	void reader_unlock () { unlock_depth (depth_slot ()); }

	std::atomic<unsigned int>* lock_depth ();
	std::atomic<unsigned int>* trylock_depth (); ///< 0 if not acquired
	void                       unlock_depth (std::atomic<unsigned int>*);

	inline void writer_lock ()
	{
		_rw_lock.lock ();
	}
	inline bool writer_trylock ()
	{
		return _rw_lock.try_lock ();
	}
	inline void writer_unlock ()
	{
		_rw_lock.unlock ();
	}

private:
	RWLock (const RWLock&)            = delete;
	RWLock& operator= (const RWLock&) = delete;

	std::shared_mutex _rw_lock;

	std::atomic<unsigned int>* depth_slot () const; ///< calling thread's depth for this lock
};

class LIBPBD_API RWLock::ReaderLock
{
public:
	ReaderLock (RWLock& rwlock, RWLock::LockFlags m = Lock);
	~ReaderLock ();

	inline void acquire ()
	{
		_depth  = _rwlock.lock_depth ();
		_locked = true;
	}

	inline bool try_acquire ()
	{
		_depth  = _rwlock.trylock_depth ();
		_locked = _depth != 0;
		return _locked;
	};

	inline void release ()
	{
		if (_locked) {
			_rwlock.unlock_depth (_depth); // the acquiring thread's depth, from any thread
		}
		_locked = false;
	}

	inline bool locked () const
	{
		return _locked;
	}

private:
	RWLock&                    _rwlock;
	bool                       _locked;
	std::atomic<unsigned int>* _depth;

	ReaderLock (RWLock::ReaderLock const&)                    = delete;
	RWLock::ReaderLock& operator= (RWLock::ReaderLock const&) = delete;
};

class LIBPBD_API RWLock::WriterLock
{
public:
	WriterLock (RWLock& rwlock, RWLock::LockFlags m = Lock);
	~WriterLock ();

	inline void acquire ()
	{
		_rwlock.writer_lock ();
		_locked = true;
	}

	inline bool try_acquire ()
	{
		_locked = _rwlock.writer_trylock ();
		return _locked;
	}

	inline void release ()
	{
		_rwlock.writer_unlock ();
		_locked = false;
	}

	inline bool locked () const
	{
		return _locked;
	}

private:
	RWLock& _rwlock;
	bool    _locked;

	WriterLock (RWLock::WriterLock const&)                    = delete;
	RWLock::WriterLock& operator= (RWLock::WriterLock const&) = delete;
};

} // namespace PBD
