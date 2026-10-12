FROM python:3.12-alpine

WORKDIR /app

# 安装依赖并配置国内 pip 镜像源
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt -i https://mirrors.aliyun.com/pypi/simple/

COPY static/ /app/static/
COPY dashboards/ /app/dashboards/
COPY app.py /app/app.py

EXPOSE 4000

CMD ["python", "app.py"]
