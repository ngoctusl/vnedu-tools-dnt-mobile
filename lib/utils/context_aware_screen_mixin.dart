import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';

/// Mixin dùng chung cho các màn hình trong IndexedStack:
/// - Đợi ensurePrefsLoaded() hoàn tất trước khi đăng ký listener (chống bắn đúp lúc khởi tạo).
/// - Khi tab đang ẩn, chỉ bật cờ [needsContextReload] = true (không bắn bão API).
/// - Khi tab được mở lại, tự cuộn về đầu trang và kích hoạt [onContextReload].
mixin ContextAwareScreenMixin<T extends StatefulWidget> on State<T> {
  int get screenTabIndex;

  int _ctxEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _ctxNamHoc = AppSharedDataStore.instance.namHoc;
  int _ctxHocKy = AppSharedDataStore.instance.hocKy;
  int _ctxCapHoc = AppSharedDataStore.instance.capHoc;

  bool needsContextReload = false;
  bool _ctxStoreAttached = false;

  /// Ghi đè để dọn state tạm/list cũ ngay khi phiên hoặc ngữ cảnh đổi.
  void onContextInvalidated() {}

  /// Ghi đè để tải lại dữ liệu khi tab đang mở (hoặc vừa quay lại tab).
  void onContextReload() {}

  bool isEpochCurrent(int reqEpoch) =>
      mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch;

  void resetPrimaryScrollToTop([List<ScrollController> extras = const []]) {
    for (final ctrl in extras) {
      if (ctrl.hasClients) ctrl.jumpTo(0);
    }
    final primary = PrimaryScrollController.maybeOf(context);
    if (primary != null && primary.hasClients) {
      primary.jumpTo(0);
    }
  }

  void attachContextAwareListeners() {
    final st = AppSharedDataStore.instance;
    _ctxEpoch = st.sessionEpoch;
    _ctxNamHoc = st.namHoc;
    _ctxHocKy = st.hocKy;
    _ctxCapHoc = st.capHoc;
    st.addTabListener(_handleTabActivated);
    st.ensurePrefsLoaded().then((_) {
      if (!mounted) return;
      _ctxEpoch = st.sessionEpoch;
      _ctxNamHoc = st.namHoc;
      _ctxHocKy = st.hocKy;
      _ctxCapHoc = st.capHoc;
      if (!_ctxStoreAttached) {
        st.addListener(_handleSharedStoreUpdate);
        _ctxStoreAttached = true;
      }
    });
  }

  void detachContextAwareListeners() {
    final st = AppSharedDataStore.instance;
    st.removeTabListener(_handleTabActivated);
    if (_ctxStoreAttached) {
      st.removeListener(_handleSharedStoreUpdate);
      _ctxStoreAttached = false;
    }
  }

  void _handleTabActivated() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == screenTabIndex &&
        needsContextReload) {
      needsContextReload = false;
      resetPrimaryScrollToTop();
      onContextReload();
    }
  }

  void _handleSharedStoreUpdate() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    final changed = _ctxEpoch != st.sessionEpoch ||
        _ctxNamHoc != st.namHoc ||
        _ctxHocKy != st.hocKy ||
        _ctxCapHoc != st.capHoc;
    if (!changed) return;

    _ctxEpoch = st.sessionEpoch;
    _ctxNamHoc = st.namHoc;
    _ctxHocKy = st.hocKy;
    _ctxCapHoc = st.capHoc;

    onContextInvalidated();
    if (st.activeTabIndex != screenTabIndex) {
      needsContextReload = true;
      return;
    }
    needsContextReload = false;
    resetPrimaryScrollToTop();
    onContextReload();
  }
}
