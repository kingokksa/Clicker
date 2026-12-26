#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cstdlib>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  std::vector<std::string> dart_arguments;
  DWORD wait_pid = 0;
  const std::string wait_prefix = "--wait-pid=";
  for (const auto& arg : command_line_arguments) {
    if (arg.rfind(wait_prefix, 0) == 0) {
      wait_pid = static_cast<DWORD>(
          std::strtoul(arg.c_str() + wait_prefix.size(), nullptr, 10));
    } else {
      dart_arguments.push_back(arg);
    }
  }
  if (wait_pid != 0) {
    HANDLE previous = OpenProcess(SYNCHRONIZE, FALSE, wait_pid);
    if (previous) {
      WaitForSingleObject(previous, 5000);
      CloseHandle(previous);
    }
  }

  project.set_dart_entrypoint_arguments(std::move(dart_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"clicker", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
