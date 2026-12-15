# QuizCraft — Ứng dụng chuẩn hóa đề Word/PDF & làm bài trắc nghiệm trên iPhone

Ứng dụng iOS thuần (SwiftUI, iOS 16+, chạy hoàn toàn offline) giúp chuẩn hóa các tệp **Word (.docx)** và **PDF** về cùng một định dạng trắc nghiệm thống nhất, giữ nguyên hình ảnh minh họa, tự nhận diện đáp án đúng và tạo bài kiểm tra tương tự **Azota**.

## Tính năng nổi bật

- **Chuẩn hóa đa định dạng Word (.docx) & PDF**:
  - Hỗ trợ đề chuẩn (`Câu 1:`, `1.`, `A. B. C. D.`, `a. b. c. d.`), câu có ảnh đính kèm (tự tách ảnh từ DOCX và PDF giữ đúng thứ tự câu hỏi, hỗ trợ chạm để phóng to).
  - Tự xử lý các file lỗi định dạng dạng nguồn đề VB/ngân hàng câu hỏi: `CAU(82) =`, `CAU(9=`, `HA(01) =`, `HA) =`, `HA=`, `HA1) =`, `TA(1, 1) =`, `TA, 1) =`, `DA(82,1) =`, `CAU(103,3) =`, `0,1) =`, `1) =`, chuỗi nối `& vbCrLf & _`.
  - **Tự động giải mã lỗi font TCVN3 (`.VnTime`)** sang tiếng Việt Unicode chuẩn.
  - Hỗ trợ câu trắc nghiệm không đánh chữ cái A/B/C/D (4 dòng liền sau câu hỏi có dấu `*` ở đáp án đúng).
- **Nhận diện đáp án đúng thông minh & Báo cáo bắt buộc**:
  - Tự nhận diện: dòng `Đáp án đúng: C`, `DA(45) = 1`, bảng đáp án cuối tệp, dấu `X` trước đáp án, dấu `*`, thẻ `[Đáp án theo .exe]`, chữ **in đậm**, **tô màu / highlight**, **gạch chân**.
  - **Mặc định A & Báo lại ngay lập tức**: Câu nào không tìm thấy dấu hiệu đáp án đúng sẽ tự gán đáp án đúng là **A** và bật bảng **Báo cáo nhập đề** liệt kê rõ số lượng + số câu cần kiểm tra.
  - **Chỉnh đáp án đúng hàng loạt (A / B / C / D)**: Chỉnh đồng loạt cho nhóm câu mặc định A, toàn bộ đề, hoặc theo khoảng câu (từ câu X đến câu Y). Chạm trực tiếp 1 lần để đổi đáp án từng câu hoặc mở trình chỉnh sửa chi tiết.
- **Làm bài kiểm tra như Azota**:
  - Chọn **làm tất cả câu hỏi** hoặc **chọn số câu tùy ý** (10, 20, 40, 50, tùy chỉnh).
  - Bật/tắt **trộn câu hỏi** và **trộn đáp án A, B, C, D**.
  - Chế độ **Luyện tập** (hiện đúng/sai + giải thích ngay) hoặc **Thi thử** (đồng hồ đếm ngược, bảng nhảy câu nhanh, nộp bài chấm thang điểm 10, chế độ **Ôn lại các câu làm sai**).

---

## Cách build file `.ipa` miễn phí trên GitHub Actions (không cần máy Mac)

1. Tạo một repository mới trên [GitHub](https://github.com/new) (Public hoặc Private đều được).
2. Tải toàn bộ thư mục `QuizCraftiOS` lên repository đó (đảm bảo giữ nguyên thư mục `.github/workflows/build-ipa.yml` và `project.yml` ở thư mục gốc của repo).
3. Mở tab **Actions** trên GitHub → chọn workflow **Build Unsigned IPA (LC Sign Ready)** → bấm **Run workflow** (hoặc chờ tự chạy sau khi push lên nhánh `main`).
4. Chờ khoảng **1–2 phút** để máy Mac của GitHub build xong → kéo xuống mục **Artifacts** và tải về **QuizCraft-IPA** (giải nén sẽ được file `QuizCraft-unsigned.ipa`).

## Cách cài lên iPhone bằng LC Sign

1. Tải file `QuizCraft-unsigned.ipa` về iPhone (qua Safari / Ứng dụng Tệp).
2. Mở ứng dụng **LC Sign** trên iPhone → nhập file `QuizCraft-unsigned.ipa`.
3. Chọn **chứng chỉ cá nhân** (`.p12` + `.mobileprovision`) của bạn → bấm **Ký (Sign)** và **Cài đặt (Install)**.
4. Sau khi cài xong, mở **QuizCraft** (hoặc mở file Word/PDF từ Zalo/Tệp rồi chọn **Chia sẻ → QuizCraft**).
