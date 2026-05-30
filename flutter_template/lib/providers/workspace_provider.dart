import 'package:flutter/material.dart';
import '../models/workspace.dart';
import '../services/workspace_service.dart';

class WorkspaceProvider extends ChangeNotifier {
  final WorkspaceService _service = WorkspaceService();
  
  List<Workspace> _workspaces = [];
  Workspace? _currentWorkspace;
  bool _isLoading = true;

  List<Workspace> get workspaces => _workspaces;
  Workspace? get currentWorkspace => _currentWorkspace;
  bool get isLoading => _isLoading;

  WorkspaceProvider() {
    _init();
  }

  void _init() {
    _service.getUserWorkspaces().listen((workspacesData) {
      _workspaces = workspacesData;
      
      // If no current workspace is selected but we have workspaces, select the first one
      if (_currentWorkspace == null && _workspaces.isNotEmpty) {
        _currentWorkspace = _workspaces.first;
      }
      // If the current workspace is no longer in the list (e.g. deleted or removed)
      else if (_currentWorkspace != null && !_workspaces.any((w) => w.workspaceId == _currentWorkspace!.workspaceId)) {
        _currentWorkspace = _workspaces.isNotEmpty ? _workspaces.first : null;
      }
      // Otherwise, update the current workspace object to reflect any changes (e.g. new members)
      else if (_currentWorkspace != null) {
        _currentWorkspace = _workspaces.firstWhere((w) => w.workspaceId == _currentWorkspace!.workspaceId);
      }

      _isLoading = false;
      notifyListeners();
    });
  }

  void switchWorkspace(Workspace workspace) {
    if (_workspaces.any((w) => w.workspaceId == workspace.workspaceId)) {
      _currentWorkspace = workspace;
      notifyListeners();
    }
  }

  Future<void> createAndSwitchWorkspace(String name) async {
    _isLoading = true;
    notifyListeners();
    
    final newWorkspace = await _service.createWorkspace(name);
    if (newWorkspace != null) {
      // It will be added via the stream, but we can set it as current preemptively
      _currentWorkspace = newWorkspace;
    }
    
    _isLoading = false;
    notifyListeners();
  }

  String? getCurrentUserRole(String userId) {
    return _currentWorkspace?.getRole(userId);
  }
}
