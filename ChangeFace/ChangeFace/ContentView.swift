//
//  ContentView.swift
//  ChangeFace
//
//  Created by ZhangShengYuan on 2025/9/27.
//

import SwiftUI
import PhotosUI

struct ContentView: View {
    @State private var sourceImage: UIImage? = nil
    @State private var targetImage: UIImage? = nil
    @State private var resultImage: UIImage? = nil
    @State private var isProcessing = false
    @State private var showingImagePicker = false
    @State private var currentImageType: ImageType = .source
    @State private var showingResultViewer = false
    @State private var errorMessage = ""

    enum ImageType {
        case source, target
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                // 标题
                Text("AI换脸")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .padding(.top)

                // 图片选择区域
                HStack(spacing: 20) {
                    // 源图片
                    VStack {
                        Text("源图片")
                            .font(.headline)
                        ImageSelectorView(image: $sourceImage, placeholder: "选择源图片")
                            .onTapGesture {
                                currentImageType = .source
                                showingImagePicker = true
                            }
                    }

                    // 目标图片
                    VStack {
                        Text("目标图片")
                            .font(.headline)
                        ImageSelectorView(image: $targetImage, placeholder: "选择目标图片")
                            .onTapGesture {
                                currentImageType = .target
                                showingImagePicker = true
                            }
                    }
                }
                .frame(height: 200)

                // 换脸按钮
                VStack(spacing: 10) {
                    Button(action: performFaceSwap) {
                        if isProcessing {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle())
                        } else {
                            Text("换脸")
                                .font(.title2)
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background((sourceImage != nil && targetImage != nil) ? Color.blue : Color.gray)
                                .cornerRadius(10)
                        }
                    }
                    .disabled(sourceImage == nil || targetImage == nil || isProcessing)

                    // 测试按钮 - 使用预设URL测试API
                    Button(action: testAPI) {
                        Text("测试API")
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.green)
                            .cornerRadius(8)
                    }
                    .disabled(isProcessing)
                }
                .padding(.horizontal)

                // 结果显示区域
                if let resultImage = resultImage {
                    VStack {
                        Text("换脸结果")
                            .font(.headline)
                        Image(uiImage: resultImage)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 200)
                            .cornerRadius(10)
                            .onTapGesture {
                                showingResultViewer = true
                            }

                        HStack {
                            Button("保存到相册") {
                                saveImageToPhotoLibrary(resultImage)
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .background(Color.green)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                    }
                }

                Spacer()
            }
            .padding()
            .sheet(isPresented: $showingImagePicker) {
                ImagePicker(image: currentImageType == .source ? $sourceImage : $targetImage)
            }
            .sheet(isPresented: $showingResultViewer) {
                if let resultImage = resultImage {
                    ImageViewer(image: resultImage)
                }
            }
            .alert("错误", isPresented: .constant(!errorMessage.isEmpty)) {
                Button("确定") {
                    errorMessage = ""
                }
            } message: {
                Text(errorMessage)
            }
        }
    }

    private func performFaceSwap() {
        guard let sourceImage = sourceImage, let targetImage = targetImage else { return }

        isProcessing = true
        errorMessage = ""

        Task {
            do {
                // 上传源图片
                let sourceURL = try await uploadImageToImgBB(sourceImage)

                // 上传目标图片
                let targetURL = try await uploadImageToImgBB(targetImage)

                // 调用Coze API进行换脸
                let resultURL = try await callCozeFaceSwapAPI(sourceURL: sourceURL, targetURL: targetURL)

                // 下载结果图片
                if let imageURL = URL(string: resultURL),
                   let imageData = try? Data(contentsOf: imageURL),
                   let resultImage = UIImage(data: imageData) {
                    await MainActor.run {
                        self.resultImage = resultImage
                        self.isProcessing = false
                    }
                } else {
                    await MainActor.run {
                        errorMessage = "无法加载结果图片"
                        isProcessing = false
                    }
                }
            } catch {
                await MainActor.run {
                    errorMessage = "换脸失败：\(error.localizedDescription)"
                    isProcessing = false
                }
            }
        }
    }

    private func uploadImageToImgBB(_ image: UIImage) async throws -> String {
        guard let imageData = image.jpegData(compressionQuality: 0.8) else {
            throw NSError(domain: "ImageError", code: -1, userInfo: [NSLocalizedDescriptionKey: "图片数据转换失败"])
        }

        let url = URL(string: "https://api.imgbb.com/1/upload")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        let boundary = UUID().uuidString
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"key\"\r\n\r\n".data(using: .utf8)!)
        body.append("1da2ecd4a7e53830f02db81c42328df0\r\n".data(using: .utf8)!)

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"image\"; filename=\"image.jpg\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(imageData)
        body.append("\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, _) = try await URLSession.shared.data(for: request)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = json["data"] as? [String: Any],
              let urlString = dataDict["url"] as? String else {
            throw NSError(domain: "ImgBBError", code: -1, userInfo: [NSLocalizedDescriptionKey: "上传图片失败"])
        }

        return urlString
    }


    private func callCozeFaceSwapAPI(sourceURL: String, targetURL: String) async throws -> String {
        let url = URL(string: "https://api.coze.cn/v1/workflow/run")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let token = "cztei_quPRYLnQahCfm4SXqbcZJMpplVDn9iCvPHxOaAluKSeTfeIF1cwYRDL86xwdMEwmw"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        print("Using Authorization: Bearer \(token)")

        let parameters: [String: Any] = [
            "workflow_id": "7554799458351120422",
            "parameters": [
                "Source_URL": sourceURL,
                "Target_URL": targetURL
            ]
        ]

        print("Coze API Request Parameters:")
        print("  Source_URL: \(sourceURL)")
        print("  Target_URL: \(targetURL)")

        request.httpBody = try JSONSerialization.data(withJSONObject: parameters)

        let (data, response) = try await URLSession.shared.data(for: request)

        // 检查HTTP响应状态
        if let httpResponse = response as? HTTPURLResponse {
            print("Coze API HTTP Status: \(httpResponse.statusCode)")
            if httpResponse.statusCode != 200 {
                if let responseString = String(data: data, encoding: .utf8) {
                    print("Coze API Error Response: \(responseString)")
                }
                throw NSError(domain: "CozeError", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "API请求失败，状态码: \(httpResponse.statusCode)"])
            }
        }

        // 打印原始响应用于调试
        if let responseString = String(data: data, encoding: .utf8) {
            print("Coze API Raw Response: \(responseString)")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "CozeError", code: -1, userInfo: [NSLocalizedDescriptionKey: "无效的JSON响应"])
        }

        // 检查API响应码
        if let code = json["code"] as? Int, code != 0 {
            let msg = json["msg"] as? String ?? "未知错误"
            throw NSError(domain: "CozeError", code: code, userInfo: [NSLocalizedDescriptionKey: "API返回错误: \(msg)"])
        }

        guard let dataString = json["data"] as? String else {
            throw NSError(domain: "CozeError", code: -1, userInfo: [NSLocalizedDescriptionKey: "响应中缺少data字段"])
        }

        // 解析内层JSON
        guard let dataJson = try JSONSerialization.jsonObject(with: dataString.data(using: .utf8)!) as? [String: Any] else {
            throw NSError(domain: "CozeError", code: -1, userInfo: [NSLocalizedDescriptionKey: "内层JSON解析失败"])
        }

        guard let content = dataJson["data"] as? String else {
            throw NSError(domain: "CozeError", code: -1, userInfo: [NSLocalizedDescriptionKey: "内层响应中缺少data字段"])
        }

        print("Coze API Content: \(content)")

        // 根据示例响应，内容格式为: "https://s.coze.cn/t/gSyyLfrRrLQ/\nsuccess"
        // 提取URL部分（去掉\nsuccess部分）
        if let newlineIndex = content.firstIndex(of: "\n") {
            let urlPart = String(content[..<newlineIndex])
            let trimmedURL = urlPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedURL.hasPrefix("https://") && trimmedURL.contains("coze.cn") {
                print("Found image URL: \(trimmedURL)")
                return trimmedURL
            }
        }

        // 如果没找到换行符，尝试直接使用整个content
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedContent.hasPrefix("https://") && trimmedContent.contains("coze.cn") {
            print("Using content as URL: \(trimmedContent)")
            return trimmedContent
        }

        throw NSError(domain: "CozeError", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法从响应中提取图片URL，内容: \(content)"])
    }

    private func testAPI() {
        guard !isProcessing else { return }

        isProcessing = true
        errorMessage = ""

        Task {
            do {
                // 使用预设的测试URL
                let testSourceURL = "https://img1.baidu.com/it/u=525511675,1690734153&fm=253&app=138&f=JPEG?w=800&h=1173"
                let testTargetURL = "https://q8.itc.cn/q_70/images01/20240626/c3ea6ac121fe45b8b9e863227522ef92.jpeg"

                print("使用测试URL进行API测试")
                print("Source: \(testSourceURL)")
                print("Target: \(testTargetURL)")
                print("Token: cztei_quPRYLnQahCfm4SXqbcZJMpplVDn9iCvPHxOaAluKSeTfeIF1cwYRDL86xwdMEwmw")

                let resultURL = try await callCozeFaceSwapAPI(sourceURL: testSourceURL, targetURL: testTargetURL)

                print("API测试成功！结果URL: \(resultURL)")

                // 下载并显示结果图片
                if let imageURL = URL(string: resultURL),
                   let imageData = try? Data(contentsOf: imageURL),
                   let resultImage = UIImage(data: imageData) {
                    await MainActor.run {
                        self.resultImage = resultImage
                        self.isProcessing = false
                        self.errorMessage = "API测试成功！"
                    }
                } else {
                    await MainActor.run {
                        errorMessage = "API调用成功但无法下载结果图片"
                        isProcessing = false
                    }
                }
            } catch {
                await MainActor.run {
                    errorMessage = "API测试失败：\(error.localizedDescription)"
                    isProcessing = false
                }
            }
        }
    }

    private func saveImageToPhotoLibrary(_ image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        errorMessage = "图片已保存到相册"
    }
}

struct ImageSelectorView: View {
    @Binding var image: UIImage?
    let placeholder: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.gray, lineWidth: 2)
                .frame(height: 150)

            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 140)
                    .cornerRadius(8)
            } else {
                VStack {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundColor(.gray)
                    Text(placeholder)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}

struct ImagePicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.presentationMode) var presentationMode

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .photoLibrary
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker

        init(_ parent: ImagePicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.image = image
            }
            parent.presentationMode.wrappedValue.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}

struct ImageViewer: View {
    let image: UIImage
    @Environment(\.presentationMode) var presentationMode

    var body: some View {
        NavigationView {
            ZStack {
                Color.black.edgesIgnoringSafeArea(.all)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .gesture(
                        MagnificationGesture()
                            .onChanged { _ in }
                    )
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button("关闭") {
                presentationMode.wrappedValue.dismiss()
            })
        }
    }
}

#Preview {
    ContentView()
}

