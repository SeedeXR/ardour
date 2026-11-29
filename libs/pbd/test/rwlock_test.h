#include <cppunit/TestFixture.h>
#include <cppunit/extensions/HelperMacros.h>
#include <atomic>

#include "pbd/rwlock.h"

class RWLockTest : public CppUnit::TestFixture
{
	CPPUNIT_TEST_SUITE (RWLockTest);
	CPPUNIT_TEST (single_thread_test);
	CPPUNIT_TEST (thread_local_test);
	CPPUNIT_TEST (run_thread_test);
	CPPUNIT_TEST (concurrent_readers_test);
	CPPUNIT_TEST (cross_thread_release_test);
#ifndef _LIBCPP_VERSION
	/* Asserts that a *new* reader (another thread) gets the lock while a writer
	 * waits. libc++'s std::shared_mutex (macOS) is writer-preferring, so this
	 * fails there, and the assert fires in a worker thread -> abort() kills the
	 * rest of the suite. Same-thread recursive read-locks are unaffected (they
	 * are counted in PBD::RWLock). See memory/todo.md backlog. */
	CPPUNIT_TEST (run_thread_sequence_test);
#endif
	CPPUNIT_TEST_SUITE_END ();

public:
	RWLockTest ();
	void single_thread_test ();
	void thread_local_test ();
	void run_thread_test ();
	void concurrent_readers_test ();
	void cross_thread_release_test ();
	void run_thread_sequence_test ();

private:
	void worker_thread ();
	static void* launch_worker (void*);

	void reader_thread_a ();
	void reader_thread_b ();
	static void* launch_reader_a (void*);
	static void* launch_reader_b (void*);

	PBD::RWLock      _rwlock;
	std::atomic<int> _sequence;
};
