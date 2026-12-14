/*

OOAsyncWorkManager.h

Simple thread pool/work unit manager.


Copyright (C) 2009-2013 Jens Ayton

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

*/

#pragma once

#include "OOEnumFlags.h"
#include "OOFoundation.h"
#include "oofnd/Object.hpp"

enum class OOAsyncWorkPriority : std::int32_t {
  kLow,
  kMedium,
  kHigh,
};
static_assert(static_cast<std::int32_t>(OOAsyncWorkPriority::kLow) == 0);
static_assert(static_cast<std::int32_t>(OOAsyncWorkPriority::kMedium) == 1);
static_assert(static_cast<std::int32_t>(OOAsyncWorkPriority::kHigh) == 2);

/*	A task: performed on a work thread by performAsyncTask(), then, if it
   has a completion (hasCompleteAsyncTask()), completed on the main thread by
   completeAsyncTask(). The manager retains a task while it is queued or
   pending.
*/
class OOAsyncWorkTask : public oo::Object {
 public:
  // Called on a work thread. There may be multiple work threads.
  virtual void performAsyncTask() = 0;

  // Whether the task has a completion (the protocol's optional method was
  // implemented).
  virtual bool hasCompleteAsyncTask() const { return false; }

  // Called on the main thread some time after performAsyncTask() completes.
  virtual void completeAsyncTask() {}

 protected:
  OOAsyncWorkTask() = default;
  ~OOAsyncWorkTask() override = default;
};

/*	The concrete managers are private to OOAsyncWorkManager.cpp.
 */
class OOAsyncWorkManager : public oo::Object {
 public:
  // The one manager, made on first use and never destroyed (borrowed).
  static OOAsyncWorkManager* sharedAsyncWorkManager();

  virtual bool addTask(OOAsyncWorkTask* task, OOAsyncWorkPriority priority);

  /*	Complete any tasks whose asynchronous portion is ready, but without
   * waiting.
   */
  virtual void completePendingTasks();

  /*	Wait for a task to complete.

          WARNING: if task is not an existing task, or does not implement
          completeAsyncTask(), this will never return.

          IMPORTANT: May only be called on the main thread.
  */
  virtual void waitForTaskToComplete(OOAsyncWorkTask* task);

  /*	Stop the work threads: request stop, wake every worker and join them. A
     worker busy with a task finishes it first; tasks still queued are dropped
     without running their completion. Afterwards addTask() refuses tasks, and
     waitForTaskToComplete() on a dropped task performs and completes it on the
     calling thread. Idempotent. Called once, on the quit path, because the
     manager itself is never destroyed.
  */
  virtual void shutdown() noexcept {}

 protected:
  OOAsyncWorkManager() = default;
  ~OOAsyncWorkManager() override;
};
